create or replace function public.set_order_status(
  p_order_id uuid,
  p_new_status text,
  p_note text default ''
)
returns void
language plpgsql
security definer
set search_path = ''
as $$

declare
  v_order public.orders%rowtype;
  v_allocation record;
  v_allowed boolean := false;
begin
  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'order_not_found'; end if;

  if p_new_status = 'cancelled' then
    v_allowed := (v_order.customer_id = auth.uid() and v_order.status = 'received')
      or public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders']);
  elsif p_new_status = 'accepted' then
    v_allowed := public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders'])
      and v_order.status = 'received';
  elsif p_new_status = 'preparing' then
    v_allowed := public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders'])
      and v_order.status = 'accepted';
  elsif p_new_status = 'ready' then
    v_allowed := public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders'])
      and v_order.status = 'preparing';
  elsif p_new_status = 'out_for_delivery' then
    v_allowed := public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders','delivery'])
      and v_order.status = 'ready';
  elsif p_new_status = 'delivered' then
    v_allowed := public.has_staff_role(v_order.branch_id, array['owner','branch_manager','orders','delivery'])
      and v_order.status = 'out_for_delivery';
  end if;
  if not v_allowed then raise exception 'invalid_status_transition_or_role'; end if;

  if p_new_status = 'cancelled' then
    if v_order.status not in ('received','accepted','preparing','awaiting_price_approval','ready') then
      raise exception 'order_can_no_longer_be_cancelled';
    end if;
    if v_order.status <> 'received' and length(trim(coalesce(p_note,''))) < 3 then
      raise exception 'cancellation_reason_required';
    end if;
    if exists (
      select 1 from public.order_items oi
      where oi.order_id = p_order_id
        and coalesce((
          select sum(a.reserved_quantity)
          from public.order_item_lot_allocations a
          where a.order_item_id = oi.id
        ), 0) <> coalesce(oi.actual_quantity, oi.requested_quantity)
    ) then
      raise exception 'order_stock_reservation_mismatch';
    end if;
    for v_allocation in
      select a.order_item_id, a.lot_id, a.reserved_quantity,
             l.unit_cost, oi.product_id
      from public.order_item_lot_allocations a
      join public.inventory_lots l on l.id = a.lot_id
      join public.order_items oi on oi.id = a.order_item_id
      where oi.order_id = p_order_id and a.reserved_quantity > 0
      order by oi.product_id, a.lot_id
      for update of a, l
    loop
      update public.inventory_lots
        set reserved_quantity = reserved_quantity - v_allocation.reserved_quantity,
            available_quantity = available_quantity + v_allocation.reserved_quantity
        where id = v_allocation.lot_id;
      update public.order_item_lot_allocations
        set released_quantity = released_quantity + reserved_quantity,
            reserved_quantity = 0
        where order_item_id = v_allocation.order_item_id and lot_id = v_allocation.lot_id;
      insert into public.inventory_movements(
        branch_id, product_id, movement_type, quantity_delta, unit_cost,
        order_id, lot_id, reason, actor_id
      ) values (
        v_order.branch_id, v_allocation.product_id, 'reservation_release',
        v_allocation.reserved_quantity, v_allocation.unit_cost,
        p_order_id, v_allocation.lot_id, 'Order cancelled; reserved stock returned', auth.uid()
      );
    end loop;
    update public.delivery_slots
      set booked_count = greatest(booked_count - 1, 0)
      where id = v_order.delivery_slot_id;
  elsif p_new_status = 'delivered' then
    -- When lot inventory is not used for an item (no reservations), finalize
    -- its actual quantity automatically so normal deliveries are not blocked.
    update public.order_items oi
      set actual_quantity = oi.requested_quantity
      where oi.order_id = p_order_id
        and oi.actual_quantity is null
        and not exists (
          select 1 from public.order_item_lot_allocations a
          where a.order_item_id = oi.id
        );
    if exists (
      select 1 from public.order_items oi
      where oi.order_id = p_order_id
        and (oi.actual_quantity is null
             or (exists (
                   select 1 from public.order_item_lot_allocations a
                   where a.order_item_id = oi.id
                 )
                 and coalesce((
                   select sum(a.reserved_quantity)
                   from public.order_item_lot_allocations a
                   where a.order_item_id = oi.id
                 ), 0) <> oi.actual_quantity))
    ) then
      raise exception 'order_stock_reservation_mismatch';
    end if;
    for v_allocation in
      select a.order_item_id, a.lot_id, a.reserved_quantity,
             l.unit_cost, oi.product_id
      from public.order_item_lot_allocations a
      join public.inventory_lots l on l.id = a.lot_id
      join public.order_items oi on oi.id = a.order_item_id
      where oi.order_id = p_order_id and a.reserved_quantity > 0
      order by oi.product_id, a.lot_id
      for update of a, l
    loop
      update public.inventory_lots
        set reserved_quantity = reserved_quantity - v_allocation.reserved_quantity,
            sold_quantity = sold_quantity + v_allocation.reserved_quantity
        where id = v_allocation.lot_id;
      update public.order_item_lot_allocations
        set sold_quantity = sold_quantity + reserved_quantity,
            reserved_quantity = 0
        where order_item_id = v_allocation.order_item_id and lot_id = v_allocation.lot_id;
      insert into public.inventory_movements(
        branch_id, product_id, movement_type, quantity_delta, unit_cost,
        order_id, lot_id, reason, actor_id
      ) values (
        v_order.branch_id, v_allocation.product_id, 'sale',
        -v_allocation.reserved_quantity, v_allocation.unit_cost,
        p_order_id, v_allocation.lot_id, 'Delivered sale', auth.uid()
      );
    end loop;
  end if;

  update public.orders
    set status = p_new_status,
        cancellation_reason = case when p_new_status = 'cancelled'
          then nullif(trim(p_note),'') else cancellation_reason end,
        payment_status = case
          when p_new_status = 'delivered' and payment_method = 'cash_on_delivery'
            then 'paid' else payment_status end,
        updated_at = now()
    where id = p_order_id;
  insert into public.order_status_events(order_id, old_status, new_status, actor_id, note)
    values (p_order_id, v_order.status, p_new_status, auth.uid(), coalesce(p_note,''));
  insert into public.customer_notifications(customer_id, branch_id, title, body, order_id)
    select customer_id, branch_id,
      case p_new_status
        when 'accepted' then 'تم قبول طلبك'
        when 'preparing' then 'جاري تجهيز طلبك'
        when 'ready' then 'طلبك جاهز!'
        when 'out_for_delivery' then 'طلبك خرج للتوصيل'
        when 'delivered' then 'تم تسليم طلبك'
        when 'cancelled' then 'تم إلغاء الطلب'
        else 'تحديث على طلبك'
      end,
      case p_new_status
        when 'accepted' then 'بدأنا تجهيز طلبك.'
        when 'preparing' then 'نجهز طلبك بعناية.'
        when 'ready' then 'طلبك جاهز والمندوب هياخذه قريب.'
        when 'out_for_delivery' then 'المندوب في طريقه إليك.'
        when 'delivered' then 'نتمنى لك وجبة شهية.'
        when 'cancelled' then coalesce(nullif(trim(p_note),''), 'تم إلغاء الطلب.')
        else coalesce(nullif(trim(p_note),''), 'تم تحديث حالة طلبك.')
      end,
      id
    from public.orders where id = p_order_id;
end;

$$;

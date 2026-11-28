package com.buddyapps.abositta_admin;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.provider.OpenableColumns;
import android.util.Base64;

import androidx.annotation.NonNull;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

public class MainActivity extends FlutterActivity {
    private static final int PICK_IMAGE = 4211;
    private MethodChannel.Result pendingImageResult;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(),
                "abu_sitta_admin/images").setMethodCallHandler((call, result) -> {
            if (!"pickImage".equals(call.method)) {
                result.notImplemented();
                return;
            }
            if (pendingImageResult != null) {
                result.error("busy", "Image picker is already open", null);
                return;
            }
            pendingImageResult = result;
            Intent intent = new Intent(Intent.ACTION_GET_CONTENT);
            intent.setType("image/*");
            startActivityForResult(Intent.createChooser(intent, "اختيار صورة المنتج"), PICK_IMAGE);
        });
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != PICK_IMAGE || pendingImageResult == null) return;
        MethodChannel.Result result = pendingImageResult;
        pendingImageResult = null;
        if (resultCode != RESULT_OK || data == null || data.getData() == null) {
            result.success(null);
            return;
        }
        try (InputStream input = getContentResolver().openInputStream(data.getData())) {
            if (input == null) throw new IllegalStateException("Unable to read selected image");
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            byte[] original = readAll(input);
            BitmapFactory.decodeByteArray(original, 0, original.length, bounds);
            int sample = 1;
            while (bounds.outWidth / sample > 1280 || bounds.outHeight / sample > 1280) {
                sample *= 2;
            }
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = sample;
            Bitmap bitmap = BitmapFactory.decodeByteArray(original, 0, original.length, options);
            if (bitmap == null) throw new IllegalArgumentException("Invalid image");
            ByteArrayOutputStream output = new ByteArrayOutputStream();
            bitmap.compress(Bitmap.CompressFormat.JPEG, 72, output);
            bitmap.recycle();
            result.success("data:image/jpeg;base64," +
                    Base64.encodeToString(output.toByteArray(), Base64.NO_WRAP));
        } catch (Exception e) {
            result.error("image_read_failed", e.getMessage(), null);
        }
    }

    private byte[] readAll(InputStream input) throws Exception {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream();
        byte[] chunk = new byte[8192];
        int count;
        while ((count = input.read(chunk)) != -1) buffer.write(chunk, 0, count);
        return buffer.toByteArray();
    }
}

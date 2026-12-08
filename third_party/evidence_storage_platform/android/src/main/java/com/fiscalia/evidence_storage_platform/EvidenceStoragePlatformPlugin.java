package com.fiscalia.evidence_storage_platform;

import android.os.StatFs;
import androidx.annotation.NonNull;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class EvidenceStoragePlatformPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private String privatePath;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        privatePath = binding.getApplicationContext().getFilesDir().getAbsolutePath();
        channel = new MethodChannel(binding.getBinaryMessenger(), "com.fiscalia.file_cast/storage");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (!"capacity".equals(call.method)) {
            result.notImplemented();
            return;
        }
        try {
            StatFs stats = new StatFs(privatePath);
            java.util.Map<String, Long> values = new java.util.HashMap<>();
            values.put("totalBytes", stats.getTotalBytes());
            values.put("availableBytes", stats.getAvailableBytes());
            result.success(values);
        } catch (Exception error) {
            result.error("STORAGE_UNAVAILABLE", "No se pudo medir el almacenamiento.", null);
        }
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
        privatePath = null;
    }
}

package dev.wizeshi.wisp_discord_sdk

import com.discord.socialsdk.DiscordSocialSdkInit
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/** Registers the Android Activity with DiscordSocialSdkInit for OAuth2 Authorize(). */
class WispDiscordSdkPlugin : FlutterPlugin, ActivityAware {
    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        // Native bridge is loaded directly from Dart via dart:ffi.
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {}

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        DiscordSocialSdkInit.setEngineActivity(binding.activity)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        DiscordSocialSdkInit.setEngineActivity(null)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        DiscordSocialSdkInit.setEngineActivity(binding.activity)
    }

    override fun onDetachedFromActivity() {
        DiscordSocialSdkInit.setEngineActivity(null)
    }
}

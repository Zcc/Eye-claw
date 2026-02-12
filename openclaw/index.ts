/**
 * Eye-Claw OpenClaw Plugin
 *
 * Provides visual memory archiving and image analysis capabilities
 * for the Eye-Claw wearable visual assistant.
 */

import { type OpenClawExtension, type Api } from "@openclaw/openclaw";

interface EyeClawConfig {
  visionEngine: {
    enabled: boolean;
    storagePath: string;
    pollerIntervalMs: number;
  };
  imageProcessing: {
    enabled: boolean;
    vlmUrl: string;
    timeoutSeconds: number;
  };
}

export default function EyeClawPlugin(_api: Api): OpenClawExtension {
  // Load configuration from environment or config file
  const config: EyeClawConfig = {
    visionEngine: {
      enabled: true,
      storagePath: process.env.EYE_CLAW_STORAGE_PATH || "./uploads",
      pollerIntervalMs: 120000,
    },
    imageProcessing: {
      enabled: true,
      vlmUrl: process.env.EYE_CLAW_VLM_URL || "",
      timeoutSeconds: 90,
    },
  };

  // Validate required configuration
  if (!config.imageProcessing.vlmUrl) {
    console.warn("[eye-claw] EYE_CLAW_VLM_URL not set - image processing disabled");
    config.imageProcessing.enabled = false;
  }

  return {
    name: "@eye-claw/openclaw",
    version: "1.0.0",

    onLoad() {
      console.log("[eye-claw] Plugin loaded");
      console.log("[eye-claw] Vision Engine:", config.visionEngine.enabled ? "enabled" : "disabled");
      console.log("[eye-claw] Image Processing:", config.imageProcessing.enabled ? "enabled" : "disabled");
    },

    onUnload() {
      console.log("[eye-claw] Plugin unloaded");
    },

    // Expose services for other plugins
    services: {
      /**
       * Analyze an image using the configured VLM service
       * @param imagePath - Path to the image file
       * @returns Analysis result text
       */
      async analyzeImage(imagePath: string): Promise<string> {
        if (!config.imageProcessing.enabled) {
          throw new Error("Image processing is disabled");
        }

        const { execSync } = await import("child_process");

        try {
          const result = execSync(
            `python3 "${__dirname}/services/analyze_image.py" "${imagePath}"`,
            {
              encoding: "utf-8",
              timeout: config.imageProcessing.timeoutSeconds * 1000,
            }
          );
          return result;
        } catch (error) {
          console.error("[eye-claw] Image analysis failed:", error);
          throw error;
        }
      },
    },
  };
}

export { type EyeClawConfig };
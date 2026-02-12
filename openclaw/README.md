# Eye-Claw OpenClaw Plugin

OpenClaw plugin for the Eye-Claw Visual Assistant project.

## Structure

```
openclaw/
├── package.json                    # OpenClaw plugin manifest
├── index.ts                        # Plugin entry point
├── config/
│   ├── eye-claw.json              # Main configuration file
│   └── image_processing.json      # Image processing (VLM) configuration
├── services/
│   ├── analyze_image.py           # Image analysis service (Python)
│   └── memory/                    # Visual memory storage
├── skills/
│   └── vision/                    # Vision engine skill
│       └── SKILL.md
└── README.md                      # This file
```

## Installation

### As OpenClaw Plugin
```bash
# Copy to OpenClaw plugins directory
cp -r openclaw /path/to/openclaw/plugins/
```

### Configuration
Set environment variables:

```bash
# Required
export EYE_CLAW_VLM_URL=http://your-vlm-server:port/v1/chat/completions

# Optional
export EYE_CLAW_STORAGE_PATH=./uploads
export EYE_CLAW_MEMORY_PATH=./memory
```

## Usage

### Via OpenClaw API
Once installed as a plugin, access services via the OpenClaw API:

```typescript
// In other plugins or OpenClaw scripts
const eyeClaw = api.getService("@eye-claw/openclaw");
const result = await eyeClaw.analyzeImage("/path/to/image.jpg");
```

### Direct Usage
```bash
# Set environment variables
export EYE_CLAW_VLM_URL=http://your-vlm-server:port/v1/chat/completions

# Process an image
python services/analyze_image.py uploads/eye_claw_xxx.jpg
```

## Services

### analyzeImage(imagePath)
Analyzes an image using the configured VLM service.

**Parameters:**
- `imagePath` (string): Path to the image file

**Returns:**
- Analysis result as a text string

**Example:**
```typescript
const result = await eyeClaw.analyzeImage("./uploads/test.jpg");
// Output: CATEGORY: Indoor\nOBJECTS: ...\nDESCRIPTION: ...
```

## Dependencies

- OpenClaw >= 2026.1.26
- Python 3.8+
- requests
- Pillow (PIL)
- Local VLM server (Ollama, LocalAI, etc.)

## License

MIT
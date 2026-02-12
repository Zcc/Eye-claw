#!/usr/bin/env python3
"""
Eye-Claw Image Processing Service

Analyzes images using local VLM API and generates visual memory descriptions.

Usage:
    python analyze_image.py <image_path>

Environment Variables:
    EYE_CLAW_VLM_URL       VLM API endpoint (default: http://localhost:8196/v1/chat/completions)
    EYE_CLAW_VLM_API_KEY   API authentication key (optional)
    EYE_CLAW_MEMORY_FILE   Path to context memory file (default: ./memory/vision_memory.jsonl)
"""

import base64
import json
import os
import sys
from pathlib import Path

import requests
from PIL import Image
import io


# Configuration from environment or defaults
VLM_URL = os.environ.get("EYE_CLAW_VLM_URL", "")
VLM_API_KEY = os.environ.get("EYE_CLAW_VLM_API_KEY", "")
MEMORY_FILE = os.environ.get(
    "EYE_CLAW_MEMORY_FILE",
    str(Path(__file__).parent / "memory" / "vision_memory.jsonl")
)


def get_context() -> str:
    """Get context from previous image recognition results."""
    context_str = ""
    try:
        if os.path.exists(MEMORY_FILE):
            with open(MEMORY_FILE, 'r') as f:
                lines = f.readlines()
                if lines:
                    # Get last 3 entries for context
                    recent = lines[-3:]
                    contexts = []
                    for line in recent:
                        entry = json.loads(line)
                        desc = entry.get('desc', '')
                        cat = entry.get('cat', '')
                        if 'Error' not in desc:
                            contexts.append(f"Previous: Category='{cat}', Description='{desc[:200]}'...")
                    if contexts:
                        context_str = " ".join(contexts)
    except Exception:
        pass
    return context_str


def analyze_image(image_path: str) -> str:
    """Analyze image using local VLM API."""
    if not VLM_URL:
        return "Error: EYE_CLAW_VLM_URL environment variable not set"

    if not os.path.exists(image_path):
        return f"Error: File not found - {image_path}"

    # Get context for continuity
    context_str = get_context()

    # Process image
    try:
        img = Image.open(image_path)
        img = img.convert('RGB')

        buffer = io.BytesIO()
        img.save(buffer, format='JPEG', quality=85)
        img_base64 = base64.b64encode(buffer.getvalue()).decode()

        # Build prompt
        prompt = (
            "Analyze this image carefully. Provide a concise but detailed list of visible physical objects and a thorough description. "
            "NO honorifics, NO preamble.\n\n"
            "Output format:\n"
            "CATEGORY: [Determine the best category]\n"
            "OBJECTS: List the most distinct physical objects seen in the frame. "
            "For each object, briefly specify its state and relative location. "
            "Do not repeat items. Limit to the top 10 most relevant objects.\n"
            "DESCRIPTION: A comprehensive narrative describing the environment, lighting, and any activities.\n\n"
        )
        if context_str:
            prompt += f"Context from recent images: {context_str}\n"

        # Build payload (OpenAI-compatible)
        headers = {"Content-Type": "application/json"}
        if VLM_API_KEY:
            headers["Authorization"] = f"Bearer {VLM_API_KEY}"

        payload = {
            "messages": [
                {
                    "role": "user",
                    "content": [
                        {"type": "image_url", "image_url": {"url": f"data:image/jpeg;base64,{img_base64}"}},
                        {"type": "text", "text": prompt}
                    ]
                }
            ],
            "max_tokens": 2048
        }

        # Call VLM API
        response = requests.post(VLM_URL, headers=headers, data=json.dumps(payload), timeout=90)

        if response.status_code == 200:
            res_json = response.json()
            if 'choices' in res_json and res_json['choices']:
                content = res_json['choices'][0]['message']['content']
                return content.strip()
            return f"Error: No choices in response"
        else:
            return f"Error: HTTP {response.status_code} - {response.text[:200]}"

    except Exception as e:
        return f"Error: {str(e)}"


def main():
    if len(sys.argv) < 2:
        print(json.dumps({"error": "Usage: python analyze_image.py <image_path>"}, ensure_ascii=False))
        sys.exit(1)

    image_path = sys.argv[1]
    result = analyze_image(image_path)

    # Output in OpenClaw plugin format
    output = {
        "result": {
            "payloads": [
                {"text": result}
            ]
        }
    }
    print(json.dumps(output, ensure_ascii=False))


if __name__ == "__main__":
    main()
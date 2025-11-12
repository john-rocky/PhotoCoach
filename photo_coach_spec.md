# Product Specification (v1)

**Name**: Photo Coach\
**Goal**: Provide real-time, one-sentence photographic advice to an
iPhone user holding the device, using OpenAI Vision + TTS every 5
seconds.

## 1. User Experience Flow

1.  Launch app → Request camera permission → Start preview.\
2.  Every **5 seconds**, capture one frame (still JPEG).\
3.  Send the frame to OpenAI Vision API with English prompt.\
4.  Model returns **one concise sentence** of advice (max \~15 words).\
5.  App **reads aloud** the advice using TTS.\
6.  Next request starts **after audio playback finishes** (to avoid
    overlap).\
7.  Display advice text overlay on camera preview.

## 2. Prompt Design

**System Prompt**: \> You are an expert photography coach. Look at the
provided image from an iPhone camera and give one short, highly
effective piece of advice in natural English. The advice should be
addressed directly to the person holding the iPhone **right now**,
helping them take a better photo in this framing. Use imperative tone,
3--10 words, no punctuation, no conjunctions. Examples: "Move closer to
subject", "Lift camera slightly", "Use softer light", "Center the face",
"Step back for balance".

**User Prompt** (each request): \> Analyze this single photo frame. Give
one short, direct, actionable advice for the photographer to improve the
shot, as if you are coaching them live. Return only the phrase.

**Structured Output (JSON)**:

``` json
{ "utterance": "Move closer to subject" }
```

## 3. API Usage

-   **Vision Endpoint**: `POST /v1/responses`
    -   Model: `gpt-4o` (vision-capable)\
    -   Input: image (base64 JPEG) + text prompt\
    -   Output: structured JSON (see above)
-   **TTS**: `POST /v1/audio/speech` or local `AVSpeechSynthesizer`
    -   Model: `tts-1` or `gpt-4o mini TTS`\
    -   Parameters: `{ voice: "alloy", input: utterance }`

## 4. Processing Rules

-   Capture JPEG: 640px long side, quality 0.75\
-   Send only one frame every 5 seconds\
-   Do not send next request until playback ends\
-   If network offline: pause and retry when back online\
-   Speech playback triggers next frame capture

## 5. State Machine

`idle → capturing → requesting → speaking → idle`\
Timer active only in `idle` state.

## 6. Privacy & Safety

-   No image storage. Send for inference only.\
-   API key stored securely (proxy recommended).\
-   No personal or face data saved.

## 7. Example Request

``` json
POST /v1/responses
{
  "model": "gpt-4o",
  "input": [
    {"role": "system", "content": [{"type": "input_text", "text": "(System prompt)"}]},
    {"role": "user", "content": [
      {"type": "input_text", "text": "(User prompt)"},
      {"type": "input_image", "image_url": "data:image/jpeg;base64,..."}
    ]}
  ],
  "response_format": {
    "type": "json_schema",
    "json_schema": {
      "name": "advice",
      "schema": {
        "type": "object",
        "properties": { "utterance": { "type": "string", "maxLength": 30 } },
        "required": ["utterance"]
      }
    }
  }
}
```

## 8. Performance Target

-   Frame capture + compression: \<100ms\
-   API response: \<1.2s\
-   TTS playback start: \<200ms\
-   Total latency: **\~1.5s per loop**

# Azure AI Speech Translation — intentionally not connected

User allowed omission if the integration cannot be completed. This ZIP contains **no Azure SDK, Speech resource key, service URL, TTS voice, or working ASR/MT/TTS pipeline**. Live Translation pages explicitly mark translated voice and captions as unavailable; original microphone audio can still be routed. Do not claim live translation works.

To add Azure safely in a follow-up product integration:

1. Create an Azure Speech resource and supported region. Microsoft Speech SDK can use `SpeechTranslationConfig` with an authorization token and region; do **not** distribute the subscription key in the Flutter APK or this ZIP.
2. Create a backend/token issuer using your own secure hosting and authentication to obtain short-lived Speech authorization tokens. Rotate tokens before expiry.
3. Add provider abstraction for streaming microphone audio, recognizing English/Tamil speech, emitting translated text events, generating Tamil/English speech where supported, and distributing voice+captions to each receiver subscription. Measure actual end-to-end latency and language/voice support.
4. Require informed consent for microphone and speaker handovers. Do not automatically send unrelated media to Azure.

Official reference: https://learn.microsoft.com/en-us/azure/ai-services/speech-service/how-to-translate-speech

**The API has NOT been called or verified.**

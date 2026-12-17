\# BASIRA — Backend API Documentation



\## 1. Overview



The BASIRA backend is built using Python, FastAPI, and Groq AI services. It connects the ESP32 wearable device with the Flutter Android application.



\### Core Services



\- AI-powered visual assistance.

\- Arabic voice recognition.

\- Text-to-speech synthesis.

\- Real-time sensor data exchange.

\- Optical character recognition (OCR).

\- Smart voice commands.

\- Hybrid microphone verification.

\- Fall event management.



\## 2. Base URL



Local development:



&#x20;   http://localhost:8000



For production, use the configured cloud backend URL.



\## 3. Authentication



All application endpoints except GET / require an API key.



Include the following HTTP header:



&#x20;   X-API-Key: YOUR\_BASIRA\_API\_KEY



Required backend environment variables:



&#x20;   BASIRA\_API\_KEY=your\_private\_api\_key

&#x20;   GROQ\_API\_KEY=your\_groq\_api\_key



Never commit actual API keys to GitHub.



\## 4. API Endpoint Reference



| Method | Endpoint | Description |

|---|---|---|

| GET | / | Public server information |

| GET | /health | Backend health status |

| POST | /chat | AI text conversation |

| POST | /vision | AI scene description |

| POST | /ocr | Text recognition |

| POST | /currency | Egyptian currency recognition |

| POST | /people | Visible people description |

| POST | /traffic | Traffic scene description |

| POST | /voice | Speech recognition and command routing |

| POST | /speak | Text-to-speech generation |

| POST | /sensors | Receive ESP32 sensor data |

| GET | /sensors/latest | Retrieve latest sensor readings |

| POST | /mic/wake | Wake-word detection |

| POST | /mic/session/start | Create hybrid recording session |

| GET | /mic/session/latest | Retrieve available recording session |

| POST | /mic/session/{session\_id}/upload | Upload microphone audio |

| POST | /mic/session/{session\_id}/verify | Verify hybrid recording |

| GET | /fall/latest | Retrieve latest fall event |

| POST | /fall/{event\_id}/ack | Acknowledge fall event |



\## 5. Server Health



\### GET /



Public endpoint.



Example response:



&#x20;   {

&#x20;     "message": "VisionGuide AI is running with Groq",

&#x20;     "provider": "Groq"

&#x20;   }



\### GET /health



Authenticated endpoint.



Example response:



&#x20;   {

&#x20;     "status": "ok",

&#x20;     "provider": "Groq"

&#x20;   }



This endpoint confirms that the backend is responding. It does not independently test Groq availability.



\## 6. AI Chat



\### POST /chat



Content-Type: application/json



Request:



&#x20;   {

&#x20;     "message": "What can BASIRA do?"

&#x20;   }



Example response:



&#x20;   {

&#x20;     "reply": "AI-generated response"

&#x20;   }



The assistant is instructed to respond in Egyptian Arabic.



\## 7. Image Analysis Services



The following endpoints accept multipart/form-data with a required file field named image.



| Endpoint | Function |

|---|---|

| /vision | Describe the surrounding scene |

| /ocr | Extract readable text |

| /currency | Identify supported Egyptian banknote denominations |

| /people | Describe visible people without identifying them |

| /traffic | Describe visible traffic signals and road conditions |



Maximum image size: 10 MiB.



Images must have an image content type and be readable by Pillow. The backend converts valid images to RGB JPEG before AI processing.



Standard example response:



&#x20;   {

&#x20;     "reply": "AI-generated description",

&#x20;     "filename": "image.jpg"

&#x20;   }



The OCR endpoint additionally returns:



&#x20;   {

&#x20;     "status": "success",

&#x20;     "reply": "Recognized text",

&#x20;     "filename": "image.jpg"

&#x20;   }



\### Safety Restrictions



\- Traffic analysis does not determine whether crossing a road is safe.

\- Currency recognition does not authenticate banknotes.

\- People detection does not identify individuals by name.

\- AI-generated descriptions may contain errors.



\## 8. Voice Assistant



\### POST /voice



Content-Type: multipart/form-data



Required field: audio



Maximum audio size: 20 MiB.



The backend transcribes Arabic speech and identifies supported commands.



Example response:



&#x20;   {

&#x20;     "action": "chat",

&#x20;     "reply": "AI-generated response",

&#x20;     "transcription": "Recognized speech"

&#x20;   }



\### Supported Voice Actions



| Action | Description |

|---|---|

| chat | General AI conversation or clarification |

| make\_call | Request a phone call |

| answer\_call | Answer an incoming call |

| reject\_call | Reject an incoming call |

| end\_call | End a phone call |

| cancel\_emergency | Request emergency cancellation |

| add\_reminder | Create an appointment reminder |

| list\_reminders | Retrieve reminders through the client |

| get\_time | Request current time or date |

| describe\_scene | Request smart vision |

| get\_location | Request current location |

| read\_ocr | Request text recognition |

| read\_obstacles | Request obstacle information |

| recognize\_people | Request people description |

| read\_currency | Request currency recognition |

| describe\_traffic | Request traffic assistance |

| navigate | Request navigation |



Additional response fields depend on the action:



\- contact\_name: Contact requested for a call.

\- destination: Requested navigation destination.

\- reminder\_title: Appointment title.

\- reminder\_time: ISO 8601 datetime with Cairo timezone offset.



The backend returns action instructions. Actual phone operations, navigation, camera access, and reminder scheduling must be handled by the mobile application.



\## 9. Text-to-Speech



\### POST /speak



Content-Type: application/json



Request:



&#x20;   {

&#x20;     "text": "مرحبا بك في بصيرة"

&#x20;   }



Response:



&#x20;   Content-Type: audio/wav



The response contains binary WAV audio.



\### Processing



\- Maximum text length: 3000 characters.

\- Text is divided into chunks of up to 180 characters.

\- Audio chunks are generated and merged.

\- WAV headers are corrected before returning the audio.



Local Flutter TTS may be used by the application as a fallback.



\## 10. ESP32 Sensor Data



\### POST /sensors



Content-Type: application/json



Example request:



&#x20;   {

&#x20;     "sensor1\_cm": 45.5,

&#x20;     "sensor2\_cm": 72.3,

&#x20;     "ax": 120,

&#x20;     "ay": -250,

&#x20;     "az": 16384,

&#x20;     "gx": 12,

&#x20;     "gy": -8,

&#x20;     "gz": 5,

&#x20;     "sound\_level1": 2500,

&#x20;     "sound\_level2": 1800,

&#x20;     "fall\_event": false

&#x20;   }



\### Sensor Fields



| Field | Type | Description |

|---|---|---|

| sensor1\_cm | float | First ultrasonic distance in cm |

| sensor2\_cm | float | Second ultrasonic distance in cm |

| ax, ay, az | integer | Accelerometer readings |

| gx, gy, gz | integer | Gyroscope readings |

| sound\_level1 | integer | First microphone sound level |

| sound\_level2 | integer | Second microphone sound level |

| fall\_event | boolean | Possible fall signal; defaults to false |



Response:



&#x20;   {

&#x20;     "status": "success",

&#x20;     "message": "Sensor data received"

&#x20;   }



\### GET /sensors/latest



Returns the most recently received sensor readings.



Response structure:



\- status: success

\- data: Latest sensor object

\- age\_seconds: Seconds elapsed since reception



If no readings have been received:



&#x20;   {

&#x20;     "status": "waiting",

&#x20;     "message": "No sensor data received yet"

&#x20;   }



Clients should check age\_seconds before using sensor readings.



\## 11. Wake-Word Detection



\### POST /mic/wake



Content-Type: multipart/form-data



Fields:



\- audio: Required glasses microphone recording.

\- phone\_audio: Optional phone microphone recording.



Audio requirements:



\- WAV format.

\- Mono channel.

\- 16000 Hz sample rate.

\- 16-bit samples.

\- Maximum 8 MiB per recording.



Primary wake phrase:



&#x20;   يا بصيرة



English and alternative Arabic phrase variants are also supported.



\### Single Microphone Mode



Example response:



&#x20;   {

&#x20;     "status": "success",

&#x20;     "mode": "single",

&#x20;     "wake\_detected": true,

&#x20;     "transcription": "يا بصيرة",

&#x20;     "verified": false

&#x20;   }



\### Hybrid Microphone Mode



Both recordings are analyzed independently.



Wake detection succeeds when at least one microphone detects the phrase.



Verification is true only when both microphones detect it.



Possible verification values:



\- both\_microphones

\- single\_microphone

\- not\_detected



The response also includes selected\_source, transcription, glasses, and phone results.



Wake-word verification is not speaker authentication.



\## 12. Hybrid Recording Sessions



The backend supports coordinated recording between the ESP32 and Android application.



\### Session Configuration



| Parameter | Value |

|---|---|

| Recording duration | 3 seconds |

| Start delay | 10 seconds |

| Session lifetime | 60 seconds |

| Maximum active sessions | 20 |

| Maximum upload size | 256 KiB |



\### POST /mic/session/start



Creates a new recording session.



Response fields:



\- status

\- session\_id

\- server\_time

\- start\_at

\- duration



Time values are Unix timestamps in seconds.



\### GET /mic/session/latest



Returns an available waiting session before its scheduled recording start.



Possible statuses:



\- ready

\- idle



\### POST /mic/session/{session\_id}/upload



Query parameter:



&#x20;   source=glasses



or:



&#x20;   source=phone



Multipart file field:



&#x20;   audio



Standard WAV requirements:



\- Mono.

\- 16000 Hz.

\- 16-bit samples.

\- Non-empty recording.



The glasses source additionally supports ADPCM audio prefixed with BAS1. Accepted compressed payload lengths are 8000, 16000, or 24000 bytes.



Response fields:



\- status

\- session\_id

\- source

\- both\_received



\### POST /mic/session/{session\_id}/verify



Processes both uploaded recordings.



Possible response states:



\- waiting: One or both recordings are missing.

\- processing: Verification is already running.

\- success: Wake-word analysis result.



Completed results are cached for the session lifetime.



\## 13. Fall Event Management



A possible fall event is created when the incoming fall\_event signal changes from false to true.



\### GET /fall/latest



Example response:



&#x20;   {

&#x20;     "status": "success",

&#x20;     "event": {

&#x20;       "event\_id": "generated-uuid",

&#x20;       "detected\_at": 1700000000.0,

&#x20;       "status": "pending"

&#x20;     }

&#x20;   }



Possible retrieval statuses:



\- idle

\- expired

\- success



Fall events expire after 120 seconds.



\### POST /fall/{event\_id}/ack



Acknowledges the matching fall event.



Response:



&#x20;   {

&#x20;     "status": "success",

&#x20;     "message": "Fall event acknowledged"

&#x20;   }



Acknowledgement changes the event status to acknowledged.



The backend does not independently confirm that a person has fallen or contact emergency services.



\## 14. HTTP Error Codes



| Code | Meaning |

|---|---|

| 200 | Successful request |

| 400 | Invalid input or unsupported format |

| 401 | Invalid or missing BASIRA API key |

| 404 | Session or event not found |

| 409 | Duplicate upload or processed session |

| 413 | Uploaded file exceeds permitted size |

| 422 | Request validation failed |

| 429 | Maximum active hybrid sessions reached |

| 500 | Internal error or missing provider configuration where propagated |

| 502 | AI provider or processing failure |

| 503 | BASIRA API security is not configured |



Typical error response:



&#x20;   {

&#x20;     "detail": "Error description"

&#x20;   }



\## 15. AI Provider Configuration



The source code currently configures:



| Service | Model |

|---|---|

| Chat | qwen/qwen3.8-27b |

| Vision | qwen/qwen3.8-27b |

| Speech recognition | whisper-large-v3-turbo |

| Text-to-speech | canopylabs/orpheus-arabic-saudi |

| TTS voice | fahad |



Model availability depends on the AI provider.



\## 16. API Testing



PowerShell example:



&#x20;   $headers = @{

&#x20;       "X-API-Key" = "YOUR\_BASIRA\_API\_KEY"

&#x20;   }



&#x20;   Invoke-RestMethod `

&#x20;       -Uri "http://localhost:8000/health" `

&#x20;       -Headers $headers



Interactive FastAPI documentation:



&#x20;   http://localhost:8000/docs



The documentation and OpenAPI routes are also protected by the API-key middleware.



\## 17. Security and Deployment Notes



\- Keep API keys outside the public repository.

\- Use HTTPS for production communication.

\- Do not expose private keys in public websites.

\- Sensor readings, fall events, and recording sessions are stored in server memory.

\- Server restarts clear the stored state.

\- The current shared state is not isolated by user or device.

\- Multi-user deployment requires additional authentication and persistent storage.

\- Review provider error messages before public production deployment.

\- Audio and images sent for AI processing may contain personal information.



\## 18. Disclaimer



BASIRA is an academic assistive technology prototype.



It is not a certified medical or safety device and must not replace established mobility aids.



\---



BASIRA — Technology That Gives Insight.




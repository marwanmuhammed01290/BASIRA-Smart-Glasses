\# BASIRA — System Architecture



\## 1. System Overview



BASIRA is an AI-powered assistive technology prototype

that integrates embedded systems, IoT communication,

cloud artificial intelligence, and mobile accessibility.



The system consists of four main layers:



\- Embedded Hardware Layer

\- Communication Layer

\- Backend and Artificial Intelligence Layer

\- Mobile Application and User Interaction Layer



\## 2. Complete System Architecture



```mermaid

flowchart TB

&#x20;   USER\[Visually Impaired User]



&#x20;   subgraph Hardware\["Embedded Hardware"]

&#x20;       US\[Ultrasonic Sensors]

&#x20;       MPU\[MPU6050]

&#x20;       MIC\[Digital Microphone]

&#x20;       ESP\[ESP32 Controller]

&#x20;       MOTOR\[Vibration Motors]



&#x20;       US --> ESP

&#x20;       MPU --> ESP

&#x20;       MIC --> ESP

&#x20;       ESP --> MOTOR

&#x20;   end



&#x20;   subgraph Cloud\["Cloud Backend"]

&#x20;       API\[FastAPI Server]

&#x20;       AUTH\[API Authentication]

&#x20;       SENSOR\[Sensor Management]

&#x20;       AI\[Groq AI Services]

&#x20;       HYBRID\[Hybrid Audio Sessions]

&#x20;       FALL\[Fall Event Management]



&#x20;       AUTH --> API

&#x20;       API --> SENSOR

&#x20;       API --> AI

&#x20;       API --> HYBRID

&#x20;       API --> FALL

&#x20;   end



&#x20;   subgraph Mobile\["Flutter Android Application"]

&#x20;       APP\[BASIRA Application]

&#x20;       CAMERA\[Phone Camera]

&#x20;       GPS\[Location Services]

&#x20;       TTS\[Local Text-to-Speech]

&#x20;       FEATURES\[Accessibility Features]



&#x20;       CAMERA --> APP

&#x20;       GPS --> APP

&#x20;       APP --> TTS

&#x20;       APP --> FEATURES

&#x20;   end



&#x20;   ESP <-->|HTTPS| AUTH

&#x20;   APP <-->|HTTPS| AUTH

&#x20;   USER --> MIC

&#x20;   USER --> APP

&#x20;   MOTOR --> USER

&#x20;   TTS --> AUDIO\[Bluetooth Audio System]

&#x20;   AUDIO --> USER

```



\## 3. System Layers



| Layer | Technology | Responsibility |

|---|---|---|

| Hardware | ESP32 | Sensor acquisition and local processing |

| Communication | Wi-Fi and HTTPS | Data exchange |

| Authentication | X-API-Key | Backend access control |

| Backend | Python and FastAPI | API and system coordination |

| Artificial Intelligence | Groq | Vision, language and speech processing |

| Mobile | Flutter and Android | User interface and accessibility |

| Feedback | Audio and vibration | User notifications |



\## 4. Sensor Data Flow



```mermaid

sequenceDiagram

&#x20;   participant S as Sensors

&#x20;   participant E as ESP32

&#x20;   participant B as Backend

&#x20;   participant A as Android App

&#x20;   participant U as User



&#x20;   S->>E: Distance and motion readings

&#x20;   E->>E: Local sensor processing



&#x20;   opt Obstacle detected

&#x20;       E->>U: Vibration feedback

&#x20;   end



&#x20;   E->>B: POST /sensors

&#x20;   B->>B: Store latest readings

&#x20;   B-->>E: Success response

&#x20;   A->>B: GET /sensors/latest

&#x20;   B-->>A: Sensor data and age

&#x20;   A->>U: Accessible information

```



Local obstacle feedback does not depend on cloud AI.



\## 5. AI Vision Workflow



```mermaid

sequenceDiagram

&#x20;   participant U as User

&#x20;   participant A as Flutter App

&#x20;   participant C as Phone Camera

&#x20;   participant B as FastAPI

&#x20;   participant G as Groq AI



&#x20;   U->>A: Request scene description

&#x20;   A->>C: Capture image

&#x20;   C-->>A: Image

&#x20;   A->>B: POST /vision

&#x20;   B->>B: Validate and convert image

&#x20;   B->>G: Image and analysis prompt

&#x20;   G-->>B: Generated description

&#x20;   B-->>A: JSON response

&#x20;   A->>U: Spoken description

```



Related image processing endpoints:



\- /vision

\- /ocr

\- /currency

\- /people

\- /traffic



The phone camera provides the visual input.



\## 6. Intelligent Voice Assistant



```mermaid

flowchart TD

&#x20;   START\[Voice Recording]

&#x20;   UPLOAD\[POST /voice]

&#x20;   STT\[Speech-to-Text]

&#x20;   COMMAND{Recognized Command?}

&#x20;   ACTION\[Return Structured Action]

&#x20;   CHAT\[AI Conversation]

&#x20;   RESPONSE\[Return Response]

&#x20;   APP\[Flutter Application]

&#x20;   TTS\[Speech Synthesis]

&#x20;   USER\[User]



&#x20;   START --> UPLOAD

&#x20;   UPLOAD --> STT

&#x20;   STT --> COMMAND

&#x20;   COMMAND -->|Yes| ACTION

&#x20;   COMMAND -->|No| CHAT

&#x20;   ACTION --> RESPONSE

&#x20;   CHAT --> RESPONSE

&#x20;   RESPONSE --> APP

&#x20;   APP --> TTS

&#x20;   TTS --> USER

```



The backend can recognize commands related to:



\- Phone calls

\- Smart reminders

\- Current time and date

\- Scene description

\- Location

\- Navigation

\- Obstacle information

\- OCR

\- Currency recognition

\- Traffic description



The mobile application is responsible for executing

supported device-level actions and requesting the

necessary Android permissions.



\## 7. Hybrid Microphone Architecture



```mermaid

sequenceDiagram

&#x20;   participant A as Android App

&#x20;   participant B as Backend

&#x20;   participant E as ESP32

&#x20;   participant G as Groq STT



&#x20;   A->>B: POST /mic/session/start

&#x20;   B-->>A: Session ID and recording time

&#x20;   E->>B: GET /mic/session/latest

&#x20;   B-->>E: Session configuration



&#x20;   par Glasses recording

&#x20;       E->>E: Capture and compress audio

&#x20;       E->>B: Upload glasses audio

&#x20;   and Phone recording

&#x20;       A->>A: Capture phone audio

&#x20;       A->>B: Upload phone audio

&#x20;   end



&#x20;   A->>B: Verify session

&#x20;   B->>G: Analyze both recordings

&#x20;   G-->>B: Transcriptions

&#x20;   B->>B: Compare wake-word results

&#x20;   B-->>A: Verification result

```



\### Hybrid Session Configuration



| Parameter | Value |

|---|---|

| Recording duration | 3 seconds |

| Scheduled start delay | 10 seconds |

| Session lifetime | 60 seconds |

| Sample rate | 16000 Hz |

| Audio channels | Mono |

| PCM sample width | 16-bit |

| ESP32 compression | 4-bit ADPCM |



The backend supports single and hybrid microphone modes.



Hybrid verification checks whether the wake phrase

appears in both recordings. It does not authenticate

the identity of the speaker.



Continuous hands-free activation remains a development

objective rather than a guaranteed current capability.



\## 8. Possible Fall Detection Workflow



```mermaid

flowchart TD

&#x20;   MPU\[MPU6050 Motion Data]

&#x20;   ESP\[ESP32 Motion Processing]

&#x20;   DETECT{Possible Fall Signal?}

&#x20;   NORMAL\[Continue Monitoring]

&#x20;   SEND\[POST /sensors]

&#x20;   EVENT\[Create Fall Event]

&#x20;   APP\[Mobile App Retrieves Event]

&#x20;   ACK\[Acknowledge Event]



&#x20;   MPU --> ESP

&#x20;   ESP --> DETECT

&#x20;   DETECT -->|No| NORMAL

&#x20;   NORMAL --> MPU

&#x20;   DETECT -->|Yes| SEND

&#x20;   SEND --> EVENT

&#x20;   EVENT --> APP

&#x20;   APP --> ACK

```



The backend provides:



\- GET /fall/latest

\- POST /fall/{event\_id}/ack



Emergency notifications and phone operations depend

on mobile application integration.



A possible fall event does not constitute medical

confirmation that a fall has occurred.



\## 9. Audio Output Architecture



```mermaid

flowchart LR

&#x20;   TEXT\[Text Response]

&#x20;   APP\[Flutter Application]

&#x20;   CLOUD\[Cloud TTS]

&#x20;   LOCAL\[Flutter TTS]

&#x20;   AUDIO\[Android Audio Output]

&#x20;   BT\[Bluetooth Receiver]

&#x20;   AMP\[Audio Amplifier]

&#x20;   SPK\[Speakers]



&#x20;   TEXT --> APP

&#x20;   APP --> CLOUD

&#x20;   APP --> LOCAL

&#x20;   CLOUD --> AUDIO

&#x20;   LOCAL --> AUDIO

&#x20;   AUDIO --> BT

&#x20;   BT --> AMP

&#x20;   AMP --> SPK

```



The backend supports cloud speech generation through

POST /speak.



Local Flutter TTS can provide speech synthesis when

cloud TTS is unavailable, subject to device support.



Local TTS does not replace cloud vision, speech

recognition, or language-model processing.



\## 10. Backend Architecture



```mermaid

flowchart TD

&#x20;   CLIENT\[ESP32 or Android Client]

&#x20;   AUTH{API Key Valid?}

&#x20;   REJECT\[Reject Request]

&#x20;   ROUTER\[FastAPI Routes]

&#x20;   VALIDATE\[Input Validation]

&#x20;   AI\[AI Processing]

&#x20;   STATE\[In-Memory State]

&#x20;   RESPONSE\[API Response]



&#x20;   CLIENT --> AUTH

&#x20;   AUTH -->|No| REJECT

&#x20;   AUTH -->|Yes| ROUTER

&#x20;   ROUTER --> VALIDATE

&#x20;   VALIDATE --> AI

&#x20;   VALIDATE --> STATE

&#x20;   AI --> RESPONSE

&#x20;   STATE --> RESPONSE

&#x20;   RESPONSE --> CLIENT

```



The public root endpoint is exempt from API-key

authentication.



\### Backend State Management



| Data | Storage |

|---|---|

| Latest sensor readings | Server memory |

| Sensor timestamps | Server memory |

| Latest fall event | Server memory |

| Hybrid recording sessions | Server memory |

| Hybrid verification results | Server memory |



The current backend does not use a persistent database.



Server restarts clear in-memory state.



\## 11. Cloud Deployment



```mermaid

flowchart LR

&#x20;   ESP\[ESP32 Smart Glasses]

&#x20;   APP\[Flutter Android App]

&#x20;   INTERNET\[Internet]

&#x20;   RENDER\[Render Cloud Hosting]

&#x20;   FASTAPI\[FastAPI Backend]

&#x20;   GROQ\[Groq AI Services]



&#x20;   ESP <-->|HTTPS| INTERNET

&#x20;   APP <-->|HTTPS| INTERNET

&#x20;   INTERNET <--> RENDER

&#x20;   RENDER --> FASTAPI

&#x20;   FASTAPI <-->|AI API| GROQ

```



GitHub hosts the project source code and documentation.



GitHub Pages hosts the public project showcase.



Render hosts the application backend.



Groq provides cloud AI processing services.



\## 12. Security Architecture



The current system includes:



\- API-key authentication

\- Environment-based secret configuration

\- HTTPS communication

\- Request validation

\- Image and audio upload limits

\- Hybrid session expiration

\- Duplicate upload prevention



\### Future Security Improvements



\- Individual device authentication

\- User-specific data isolation

\- API rate limiting

\- Secure credential rotation

\- Persistent storage

\- Restricted CORS configuration

\- Privacy and consent management



The current architecture is intended for an academic

prototype, not a production multi-user deployment.



\## 13. Offline and Online Capabilities



| Feature | Internet Requirement |

|---|---|

| Ultrasonic distance measurement | No |

| Local vibration feedback | No |

| Local motion processing | No |

| Local Flutter TTS | No, if voice resources are installed |

| Cloud sensor synchronization | Yes |

| AI vision | Yes |

| Cloud speech recognition | Yes |

| AI conversation | Yes |

| Hybrid microphone verification | Yes |

| Cloud fall event synchronization | Yes |



\## 14. Future Architecture Improvements



\- Fully integrated hands-free voice activation

\- Edge AI processing

\- Offline speech recognition

\- Persistent database integration

\- Multi-user support

\- Advanced obstacle classification

\- Improved fall detection validation

\- Device monitoring dashboard

\- Battery optimization

\- Additional accessibility testing



\## 15. Related Documentation



\- \[Installation Guide](INSTALLATION.md)

\- \[Backend API Documentation](API.md)

\- \[Hardware Documentation](HARDWARE.md)

\- \[Project README](../README.md)



\## 16. Safety Disclaimer



BASIRA is an academic assistive technology prototype.



AI-generated descriptions, sensor readings, and

possible fall events may be incomplete or inaccurate.



The system must not replace established mobility aids,

medical devices, or professional emergency services.



\---



\*\*BASIRA — Technology That Gives Insight.\*\*




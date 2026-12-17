\# BASIRA — Installation \& Setup Guide



\## 1. Overview



BASIRA is an AI-powered assistive wearable system combining:



\- ESP32-based smart glasses.

\- Flutter Android application.

\- Python FastAPI backend.

\- Cloud AI services.

\- Voice and haptic feedback.



\## 2. System Requirements



\### Software



\- Git

\- Flutter SDK

\- Android Studio

\- Android SDK

\- Python 3

\- Arduino IDE

\- ESP32 Board Package

\- Internet connection



\### Hardware



\- ESP32 Development Board

\- 2 × HC-SR04P Ultrasonic Sensors

\- MPU6050 Motion Sensor

\- 2 × INMP441 Digital Microphones

\- Bluetooth Audio Receiver

\- Audio Amplifier and Speakers

\- Vibration Motors

\- Rechargeable Battery and Power Circuit



\## 3. Clone the Repository



```bash

git clone https://github.com/marwanmuhammed01290/BASIRA-Smart-Glasses.git

cd BASIRA-Smart-Glasses

```



\## 4. Backend Setup



Navigate to the backend directory:



```powershell

cd backend

python -m venv venv

.\\venv\\Scripts\\Activate.ps1

```



Install dependencies if requirements.txt is available:



```powershell

pip install -r requirements.txt

```



\### Environment Variables



Create a local `.env` file and configure the API keys required by the backend.



Example:



```env

GROQ\_API\_KEY=your\_api\_key\_here

```



Additional variables may be required depending on the configured AI providers.



Never upload your actual API keys or `.env` file to GitHub.



\### Start the Backend



```powershell

uvicorn main:app --host 0.0.0.0 --port 8000

```



FastAPI interactive documentation:



```text

http://localhost:8000/docs

```



\## 5. Flutter Application Setup



Open a new terminal in the repository directory:



```powershell

cd mobile\_app

flutter doctor

flutter pub get

flutter devices

flutter run

```



Configure the backend URL inside the application before running it.



For physical Android devices, use the server's accessible network IP address or deployed cloud URL.



\### Build Android APK



```powershell

flutter build apk --release

```



Generated APK location:



```text

build/app/outputs/flutter-apk/app-release.apk

```



\## 6. ESP32 Firmware Setup



1\. Open Arduino IDE.

2\. Install the ESP32 board package.

3\. Connect the ESP32 using a USB cable.

4\. Open the firmware file:



```text

firmware/BASIRA\_ESP32/BASIRA\_ESP32.ino

```



5\. Configure Wi-Fi credentials locally.

6\. Configure the backend endpoint URLs.

7\. Select the correct ESP32 board and COM port.

8\. Compile and upload the firmware.

9\. Open Serial Monitor to verify operation.



Do not publish personal Wi-Fi credentials.



\## 7. Hardware Pin Configuration



| Component | Signal | ESP32 GPIO |

|---|---|---|

| Ultrasonic Sensor 1 | TRIG | 18 |

| Ultrasonic Sensor 1 | ECHO | 19 |

| Ultrasonic Sensor 2 | TRIG | 25 |

| Ultrasonic Sensor 2 | ECHO | 26 |

| MPU6050 | SDA | 21 |

| MPU6050 | SCL | 22 |

| Microphone 1 | WS | 33 |

| Microphone 1 | SCK | 32 |

| Microphone 1 | SD | 27 |

| Microphone 2 | WS | 12 |

| Microphone 2 | SCK | 13 |

| Microphone 2 | SD | 23 |

| Vibration Motor 1 | Control | 14 |

| Vibration Motor 2 | Control | 16 |



Verify voltage compatibility before connecting any hardware.



ESP32 GPIO pins are not 5V tolerant.



\## 8. Running the Complete System



1\. Start the FastAPI backend or use the deployed server.

2\. Connect the ESP32 to Wi-Fi.

3\. Launch the BASIRA Android application.

4\. Connect the Bluetooth audio device.

5\. Verify sensor communication.

6\. Test obstacle detection.

7\. Test the voice assistant.

8\. Test AI vision and audio feedback.



Wake phrase:



```text

يا بصيرة

```



\## 9. Troubleshooting



| Problem | Suggested Solution |

|---|---|

| Backend unavailable | Check server status and URL |

| ESP32 connection failed | Verify Wi-Fi credentials |

| Sensor readings unavailable | Check wiring and server communication |

| AI services unavailable | Check API keys and provider limits |

| No audio output | Check Bluetooth and Android TTS settings |

| Flutter build failed | Run flutter doctor and check SDK compatibility |

| Slow response | Check internet connection and backend availability |



Local Flutter TTS can provide speech synthesis without cloud TTS, but cloud-dependent AI features still require their corresponding services.



\## 10. Safety Notice



BASIRA is an academic research prototype.



It is not a certified medical or safety device and must not replace established mobility aids.



\## 11. Official Links



\- Website: https://marwanmuhammed01290.github.io/BASIRA-Smart-Glasses/

\- Repository: https://github.com/marwanmuhammed01290/BASIRA-Smart-Glasses

\- Releases: https://github.com/marwanmuhammed01290/BASIRA-Smart-Glasses/releases



\---



\*\*BASIRA — Technology That Gives Insight.\*\*




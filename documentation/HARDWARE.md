\# BASIRA — Hardware Documentation



\## 1. Hardware Overview



BASIRA combines embedded systems, environmental sensors,

motion detection, digital audio processing, wireless

communication, and haptic feedback to assist visually

impaired users.



The ESP32 acts as the main embedded controller.



\## 2. Hardware Components



| Component | Quantity | Function |

|---|---:|---|

| ESP32 Development Board | 1 | Main embedded controller |

| HC-SR04P | 2 | Ultrasonic obstacle detection |

| MPU6050 | 1 | Motion and possible fall detection |

| INMP441 | 2 | Digital audio capture |

| Vibration Motor | 2 | Haptic obstacle alerts |

| Bluetooth Audio Receiver | 1 | Wireless audio reception |

| Audio Amplifier | 1 | Speaker amplification |

| Speakers | 2 | Audible feedback |

| 3.7V Li-ion Battery | 1 | Portable power supply |

| TP4056 Protection Module | 1 | Battery charging and protection |

| 5V Boost Converter | 1 | Voltage conversion |

| 2N2222 Transistor | 2 | Proposed vibration motor drivers |

| 1N4007 Diode | 2 | Proposed motor flyback protection |

| Power Switch | 1 | System power control |



The second microphone is currently disabled in firmware.



\## 3. Hardware Architecture



```mermaid

flowchart TD

&#x20;   U1\[Ultrasonic Sensor 1] --> ESP\[ESP32]

&#x20;   U2\[Ultrasonic Sensor 2] --> ESP

&#x20;   MPU\[MPU6050] --> ESP

&#x20;   MIC1\[INMP441 Microphone 1] --> ESP

&#x20;   MIC2\[Microphone 2 - Disabled] -.-> ESP

&#x20;   ESP --> M1\[Vibration Motor 1]

&#x20;   ESP --> M2\[Vibration Motor 2]

&#x20;   ESP <-->|Wi-Fi / HTTPS| API\[FastAPI Backend]

&#x20;   API <-->|HTTPS| APP\[Flutter Android App]

&#x20;   APP --> BT\[Bluetooth Audio Receiver]

&#x20;   BT --> AMP\[Audio Amplifier]

&#x20;   AMP --> SPK\[Speakers]

&#x20;   BAT\[Li-ion Battery] --> CHG\[Charging and Protection]

&#x20;   CHG --> BOOST\[5V Boost Converter]

&#x20;   BOOST --> ESP

```



\## 4. ESP32 Pin Configuration



\### Ultrasonic Sensors



| Sensor | Signal | GPIO |

|---|---|---:|

| Sensor 1 | TRIG | 18 |

| Sensor 1 | ECHO | 19 |

| Sensor 2 | TRIG | 25 |

| Sensor 2 | ECHO | 26 |



\### MPU6050



| Signal | GPIO |

|---|---:|

| SDA | 21 |

| SCL | 22 |



I2C address: 0x68



Accelerometer range: ±2g



\### INMP441 Digital Microphones



| Microphone | Signal | GPIO |

|---|---|---:|

| MIC1 | WS | 33 |

| MIC1 | SCK | 32 |

| MIC1 | SD | 27 |

| MIC2 | WS | 12 |

| MIC2 | SCK | 13 |

| MIC2 | SD | 23 |



MIC1 uses I2S\_NUM\_0.



MIC2 pins are reserved, but the microphone is disabled

in the current firmware pending repair.



\### Vibration Motors



| Component | Control GPIO |

|---|---:|

| Motor 1 | 14 |

| Motor 2 | 16 |



Use suitable external motor driver circuits.

Do not connect vibration motors directly to ESP32 GPIO pins.



\## 5. Obstacle Detection



The two ultrasonic sensors measure distance using

the time-of-flight principle.



Distance equation:



&#x20;   Distance (cm) = Echo Duration (us) × 0.0343 / 2



\### Distance Classification



| Distance | Firmware Status |

|---|---|

| Below 50 cm | DANGER |

| 50–100 cm | WARNING |

| Above 100 cm | SAFE |

| No valid echo | NO ECHO |



Each vibration motor is activated independently when

its corresponding sensor reports a valid distance

below 50 cm.



Obstacle detection and vibration control operate locally

on the ESP32 without requiring an internet connection.



A SAFE classification only represents the measured

distance category. It does not guarantee a safe path.



\## 6. Possible Fall Detection



The MPU6050 continuously measures acceleration

and angular velocity.



Acceleration magnitude:



&#x20;   g = sqrt(ax² + ay² + az²)



Acceleration values are normalized using 16384 LSB/g.



\### Detection Algorithm



1\. Read acceleration and gyroscope measurements.

2\. Calculate the acceleration magnitude.

3\. Detect a low-acceleration condition below 0.5g.

4\. Check for an impact above 1.8g within one second.

5\. Generate a possible fall event.

6\. Send the event to the backend.



\### Configuration



| Parameter | Value |

|---|---|

| Low acceleration threshold | 0.5g |

| Impact threshold | 1.8g |

| Detection window | 1000 ms |

| Event cooldown | 30 seconds |

| Motion sampling interval | 20 ms |

| Nominal sampling frequency | 50 Hz |



The algorithm detects possible falls and is not

a medically validated fall detection system.



\## 7. Digital Audio System



The active INMP441 microphone captures digital audio

through the I2S interface.



\### Audio Configuration



| Parameter | Value |

|---|---|

| Sample rate | 16000 Hz |

| Input sample width | 32-bit |

| Processed sample width | 16-bit |

| Channels | Mono |

| Standard audio format | PCM WAV |

| Hybrid audio compression | 4-bit ADPCM |



\### Audio Compression



Hybrid microphone sessions use ADPCM compression

to reduce memory usage and network payload size.



| Recording Duration | PCM Payload | ADPCM Payload |

|---|---:|---:|

| 1 second | 32 KB | 8 KB |

| 2 seconds | 64 KB | 16 KB |

| 3 seconds | 96 KB | 24 KB |



Compression ratio: approximately 4:1.



Values exclude file headers and network overhead.



Compressed audio is identified using the BAS1 header.



\## 8. Hybrid Microphone System



The ESP32 periodically checks the backend for

available hybrid recording sessions.



The system supports synchronized audio recording

between the glasses and Android application.



Workflow:



1\. Retrieve an available recording session.

2\. Calculate the scheduled recording start.

3\. Capture audio using MIC1.

4\. Compress the recording using ADPCM.

5\. Upload the compressed audio through HTTPS.

6\. Allow the backend to compare the glasses and

&#x20;  phone microphone results.



The current firmware also supports a manual wake-word

test using the r command in Serial Monitor.



Periodic ambient audio uploads are disabled.



\## 9. Wireless Communication



| Parameter | Configuration |

|---|---|

| Network | Wi-Fi |

| Transport | HTTPS |

| Authentication | X-API-Key |

| Certificate validation | Root CA certificate |

| Sensor reporting interval | Nominally 2000 ms |

| Hybrid session polling | Nominally 500 ms |

| Serial baud rate | 115200 |



Actual network intervals may vary due to connection

latency and audio processing.



\## 10. Embedded Multitasking



The firmware uses FreeRTOS tasks to separate

important hardware operations.



| Task | Function |

|---|---|

| Distance Task | Ultrasonic sensing and vibration control |

| Fall Task | Motion monitoring and possible fall detection |

| Main Loop | Network communication and audio operations |



Local sensing tasks can continue while the main loop

performs network operations.



\## 11. Power Supply



The planned power architecture consists of:



&#x20;   3.7V Li-ion Battery

&#x20;           |

&#x20;   Charging and Protection Module

&#x20;           |

&#x20;   Power Switch / 5V Boost Converter

&#x20;           |

&#x20;   Compatible System Power Inputs



Verify the voltage and current requirements of every

component before connecting the power supply.



Important precautions:



\- ESP32 GPIO pins are not 5V tolerant.

\- Use appropriate voltage regulation and level shifting.

\- Connect the INMP441 microphones to a suitable 3.3V supply.

\- Use external motor drivers and flyback protection.

\- Maintain a common ground where required.

\- Use a protected rechargeable battery.

\- Verify charging and load-sharing behavior.

\- Avoid short circuits and battery over-discharge.



\## 12. Prototype Images



\### Front View



!\[BASIRA Front View](../hardware/basira-front.jpg)



\### Side View



!\[BASIRA Side View](../hardware/basira-side.jpg)



\### Back View



!\[BASIRA Back View](../hardware/basira-back.jpg)



\## 13. Current Limitations



\- The second digital microphone is disabled.

\- Cloud AI services require internet connectivity.

\- Ultrasonic sensing has environmental limitations.

\- Missing echoes do not guarantee an obstacle-free path.

\- Fall detection thresholds require further validation.

\- Battery runtime requires practical measurement.

\- Continuous hands-free wake-word activation is not

&#x20; implemented in the current firmware.



\## 14. Related Documentation



\- \[Installation Guide](INSTALLATION.md)

\- \[Backend API Documentation](API.md)

\- \[ESP32 Firmware](../firmware/BASIRA\_ESP32/)



\## 15. Safety Notice



BASIRA is an academic assistive technology prototype.

It must not replace certified mobility aids or

professional medical and emergency systems.



\---



\*\*BASIRA — Technology That Gives Insight.\*\*




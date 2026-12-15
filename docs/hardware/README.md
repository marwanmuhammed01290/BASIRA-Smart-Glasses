

\# BASIRA - Hardware Documentation



\## Overview



BASIRA uses an ESP32-based embedded system to collect sensor data, capture voice commands, communicate with the cloud server, and provide assistive feedback.



\## 1. Ultrasonic Sensor 1



| Sensor Pin | ESP32 Pin |

|---|---|

| TRIG | GPIO 18 |

| ECHO | GPIO 19 |

| VCC | 5V |

| GND | GND |



\## 2. Ultrasonic Sensor 2



| Sensor Pin | ESP32 Pin |

|---|---|

| TRIG | GPIO 25 |

| ECHO | GPIO 26 |

| VCC | 5V |

| GND | GND |



\## 3. MPU6050 Motion Sensor



| Sensor Pin | ESP32 Pin |

|---|---|

| SDA | GPIO 21 |

| SCL | GPIO 22 |

| VCC | 3.3V |

| GND | GND |



Communication Protocol: I2C



I2C Address: 0x68



\## 4. INMP441 Microphone 1



| Microphone Pin | ESP32 Pin |

|---|---|

| WS | GPIO 33 |

| SCK | GPIO 32 |

| SD | GPIO 27 |

| VDD | 3.3V |

| GND | GND |



\## 5. INMP441 Microphone 2



| Microphone Pin | ESP32 Pin |

|---|---|

| WS | GPIO 12 |

| SCK | GPIO 13 |

| SD | GPIO 14 |

| VDD | 3.3V |

| GND | GND |



Communication Protocol: I2S



Audio Sample Rate: 16000 Hz



\## 6. Audio System



\- Bluetooth Audio Receiver

\- Audio Amplifier

\- 2 × 8 Ohm Speakers

\- Arabic Voice Feedback



\## 7. Haptic Feedback



\- 2 × Coin Vibration Motors

\- 2N2222 Transistors

\- Flyback Protection Diodes

\- Directional Obstacle Alerts



Motor GPIO assignments must be verified against the final firmware.



\## 8. Power Supply



\- 3.7V 2000mAh Li-ion Battery

\- TP4056 USB-C Charging Module with Protection

\- DC-DC 5V Boost Converter

\- Power Switch



\## 9. Safety Notes



\- All components must share a common ground.

\- ESP32 GPIO pins must not receive 5V signals directly.

\- Verify ultrasonic ECHO voltage compatibility.

\- Use transistor drivers for vibration motors.

\- Verify the battery protection and charging circuit.



\## 10. Communication Protocols



| Protocol | Purpose |

|---|---|

| I2C | Motion Sensor |

| I2S | Digital Microphones |

| Wi-Fi | Cloud Communication |

| Bluetooth | Audio Output |

| HTTP/REST | Backend Integration |

| GPIO | Sensors and Haptic Feedback |



\---



BASIRA - Technology That Gives Insight




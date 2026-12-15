#include <Arduino.h>
#include <Wire.h>
#include <driver/i2s.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <time.h>
#include <vector>
#include <math.h>
#include <ArduinoJson.h>
#include <sys/time.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>

// =====================================
//             WIFI SETTINGS
// =====================================
const char* WIFI_SSID = "YOUR_WIFI_SSID";
const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";
const char* SERVER_URL = "https://basira-backend-aiab.onrender.com/sensors";
const char* WAKE_URL = "https://basira-backend-aiab.onrender.com/mic/wake";

const char* BASIRA_API_KEY = "a4330f6c3e326237270af2ff4ebbf319b11faf969e9ba133d768e8b92231eb2a";
const char* ROOT_CA = R"PEM(-----BEGIN CERTIFICATE-----
MIIFazCCA1OgAwIBAgIRAIIQz7DSQONZRGPgu2OCiwAwDQYJKoZIhvcNAQELBQAw
TzELMAkGA1UEBhMCVVMxKTAnBgNVBAoTIEludGVybmV0IFNlY3VyaXR5IFJlc2Vh
cmNoIEdyb3VwMRUwEwYDVQQDEwxJU1JHIFJvb3QgWDEwHhcNMTUwNjA0MTEwNDM4
WhcNMzUwNjA0MTEwNDM4WjBPMQswCQYDVQQGEwJVUzEpMCcGA1UEChMgSW50ZXJu
ZXQgU2VjdXJpdHkgUmVzZWFyY2ggR3JvdXAxFTATBgNVBAMTDElTUkcgUm9vdCBY
MTCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBAK3oJHP0FDfzm54rVygc
h77ct984kIxuPOZXoHj3dcKi/vVqbvYATyjb3miGbESTtrFj/RQSa78f0uoxmyF+
0TM8ukj13Xnfs7j/EvEhmkvBioZxaUpmZmyPfjxwv60pIgbz5MDmgK7iS4+3mX6U
A5/TR5d8mUgjU+g4rk8Kb4Mu0UlXjIB0ttov0DiNewNwIRt18jA8+o+u3dpjq+sW
T8KOEUt+zwvo/7V3LvSye0rgTBIlDHCNAymg4VMk7BPZ7hm/ELNKjD+Jo2FR3qyH
B5T0Y3HsLuJvW5iB4YlcNHlsdu87kGJ55tukmi8mxdAQ4Q7e2RCOFvu396j3x+UC
B5iPNgiV5+I3lg02dZ77DnKxHZu8A/lJBdiB3QW0KtZB6awBdpUKD9jf1b0SHzUv
KBds0pjBqAlkd25HN7rOrFleaJ1/ctaJxQZBKT5ZPt0m9STJEadao0xAH0ahmbWn
OlFuhjuefXKnEgV4We0+UXgVCwOPjdAvBbI+e0ocS3MFEvzG6uBQE3xDk3SzynTn
jh8BCNAw1FtxNrQHusEwMFxIt4I7mKZ9YIqioymCzLq9gwQbooMDQaHWBfEbwrbw
qHyGO0aoSCqI3Haadr8faqU9GY/rOPNk3sgrDQoo//fb4hVC1CLQJ13hef4Y53CI
rU7m2Ys6xt0nUW7/vGT1M0NPAgMBAAGjQjBAMA4GA1UdDwEB/wQEAwIBBjAPBgNV
HRMBAf8EBTADAQH/MB0GA1UdDgQWBBR5tFnme7bl5AFzgAiIyBpY9umbbjANBgkq
hkiG9w0BAQsFAAOCAgEAVR9YqbyyqFDQDLHYGmkgJykIrGF1XIpu+ILlaS/V9lZL
ubhzEFnTIZd+50xx+7LSYK05qAvqFyFWhfFQDlnrzuBZ6brJFe+GnY+EgPbk6ZGQ
3BebYhtF8GaV0nxvwuo77x/Py9auJ/GpsMiu/X1+mvoiBOv/2X/qkSsisRcOj/KK
NFtY2PwByVS5uCbMiogziUwthDyC3+6WVwW6LLv3xLfHTjuCvjHIInNzktHCgKQ5
ORAzI4JMPJ+GslWYHb4phowim57iaztXOoJwTdwJx4nLCgdNbOhdjsnvzqvHu7Ur
TkXWStAmzOVyyghqpZXjFaH3pO3JLF+l+/+sKAIuvtd7u+Nxe5AW0wdeRlN8NwdC
jNPElpzVmbUq4JUagEiuTDkHzsxHpFKVK7q4+63SM1N95R1NbdWhscdCb+ZAJzVc
oyi3B43njTOQ5yOf+1CceWxG1bQVs5ZufpsMljq4Ui0/1lvh+wjChP4kqKOJ2qxq
4RgqsahDYVvTH9w7jXbyLeiNdd8XM2w9U/t7y0Ff/9yi0GE44Za4rF2LN9d11TPA
mRGunUHBcnWEvgJBQl9nJEiU0Zsnvgc/ubhPgXRR4Xq37Z0j4r7g1SgEEzwxA57d
emyPxgcYxn/eR44/KJ4EBs+lVDR3veyJm+kXQ99b21/+jh5Xos1AnX5iItreGCc=
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIICGzCCAaGgAwIBAgIQQdKd0XLq7qeAwSxs6S+HUjAKBggqhkjOPQQDAzBPMQsw
CQYDVQQGEwJVUzEpMCcGA1UEChMgSW50ZXJuZXQgU2VjdXJpdHkgUmVzZWFyY2gg
R3JvdXAxFTATBgNVBAMTDElTUkcgUm9vdCBYMjAeFw0yMDA5MDQwMDAwMDBaFw00
MDA5MTcxNjAwMDBaME8xCzAJBgNVBAYTAlVTMSkwJwYDVQQKEyBJbnRlcm5ldCBT
ZWN1cml0eSBSZXNlYXJjaCBHcm91cDEVMBMGA1UEAxMMSVNSRyBSb290IFgyMHYw
EAYHKoZIzj0CAQYFK4EEACIDYgAEzZvVn4CDCuwJSvMWSj5cz3es3mcFDR0HttwW
+1qLFNvicWDEukWVEYmO6gbf9yoWHKS5xcUy4APgHoIYOIvXRdgKam7mAHf7AlF9
ItgKbppbd9/w+kHsOdx1ymgHDB/qo0IwQDAOBgNVHQ8BAf8EBAMCAQYwDwYDVR0T
AQH/BAUwAwEB/zAdBgNVHQ4EFgQUfEKWrt5LSDv6kviejM9ti6lyN5UwCgYIKoZI
zj0EAwMDaAAwZQIwe3lORlCEwkSHRhtFcP9Ymd70/aTSVaYgLXTWNLxBo1BfASdW
tL4ndQavEi51mI38AjEAi/V3bNTIZargCyzuFJ0nN6T5U6VR5CmD1/iQMVtCnwr1
/q4AaOeMSQ+2b1tbFfLn
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIIFVzCCAz+gAwIBAgINAgPlk28xsBNJiGuiFzANBgkqhkiG9w0BAQwFADBHMQsw
CQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEU
MBIGA1UEAxMLR1RTIFJvb3QgUjEwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAw
MDAwWjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZp
Y2VzIExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjEwggIiMA0GCSqGSIb3DQEBAQUA
A4ICDwAwggIKAoICAQC2EQKLHuOhd5s73L+UPreVp0A8of2C+X0yBoJx9vaMf/vo
27xqLpeXo4xL+Sv2sfnOhB2x+cWX3u+58qPpvBKJXqeqUqv4IyfLpLGcY9vXmX7w
Cl7raKb0xlpHDU0QM+NOsROjyBhsS+z8CZDfnWQpJSMHobTSPS5g4M/SCYe7zUjw
TcLCeoiKu7rPWRnWr4+wB7CeMfGCwcDfLqZtbBkOtdh+JhpFAz2weaSUKK0Pfybl
qAj+lug8aJRT7oM6iCsVlgmy4HqMLnXWnOunVmSPlk9orj2XwoSPwLxAwAtcvfaH
szVsrBhQf4TgTM2S0yDpM7xSma8ytSmzJSq0SPly4cpk9+aCEI3oncKKiPo4Zor8
Y/kB+Xj9e1x3+naH+uzfsQ55lVe0vSbv1gHR6xYKu44LtcXFilWr06zqkUspzBmk
MiVOKvFlRNACzqrOSbTqn3yDsEB750Orp2yjj32JgfpMpf/VjsPOS+C12LOORc92
wO1AK/1TD7Cn1TsNsYqiA94xrcx36m97PtbfkSIS5r762DL8EGMUUXLeXdYWk70p
aDPvOmbsB4om3xPXV2V4J95eSRQAogB/mqghtqmxlbCluQ0WEdrHbEg8QOB+DVrN
VjzRlwW5y0vtOUucxD/SVRNuJLDWcfr0wbrM7Rv1/oFB2ACYPTrIrnqYNxgFlQID
AQABo0IwQDAOBgNVHQ8BAf8EBAMCAYYwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4E
FgQU5K8rJnEaK0gnhS9SZizv8IkTcT4wDQYJKoZIhvcNAQEMBQADggIBAJ+qQibb
C5u+/x6Wki4+omVKapi6Ist9wTrYggoGxval3sBOh2Z5ofmmWJyq+bXmYOfg6LEe
QkEzCzc9zolwFcq1JKjPa7XSQCGYzyI0zzvFIoTgxQ6KfF2I5DUkzps+GlQebtuy
h6f88/qBVRRiClmpIgUxPoLW7ttXNLwzldMXG+gnoot7TiYaelpkttGsN/H9oPM4
7HLwEXWdyzRSjeZ2axfG34arJ45JK3VmgRAhpuo+9K4l/3wV3s6MJT/KYnAK9y8J
ZgfIPxz88NtFMN9iiMG1D53Dn0reWVlHxYciNuaCp+0KueIHoI17eko8cdLiA6Ef
MgfdG+RCzgwARWGAtQsgWSl4vflVy2PFPEz0tv/bal8xa5meLMFrUKTX5hgUvYU/
Z6tGn6D/Qqc6f1zLXbBwHSs09dR2CQzreExZBfMzQsNhFRAbd03OIozUhfJFfbdT
6u9AWpQKXCBfTkBdYiJ23//OYb2MI3jSNwLgjt7RETeJ9r/tSQdirpLsQBqvFAnZ
0E6yove+7u7Y/9waLd64NnHi/Hm3lCXRSHNboTXns5lndcEZOitHTtNCjv0xyBZm
2tIMPNuzjsmhDYAPexZ3FL//2wmUspO8IFgV6dtxQ/PeEMMA3KgqlbbC1j+Qa3bb
bP6MvPJwNQzcmRk13NfIRmPVNnGuV/u3gm3c
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIIFVzCCAz+gAwIBAgINAgPlrsWNBCUaqxElqjANBgkqhkiG9w0BAQwFADBHMQsw
CQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEU
MBIGA1UEAxMLR1RTIFJvb3QgUjIwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAw
MDAwWjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZp
Y2VzIExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjIwggIiMA0GCSqGSIb3DQEBAQUA
A4ICDwAwggIKAoICAQDO3v2m++zsFDQ8BwZabFn3GTXd98GdVarTzTukk3LvCvpt
nfbwhYBboUhSnznFt+4orO/LdmgUud+tAWyZH8QiHZ/+cnfgLFuv5AS/T3KgGjSY
6Dlo7JUle3ah5mm5hRm9iYz+re026nO8/4Piy33B0s5Ks40FnotJk9/BW9BuXvAu
MC6C/Pq8tBcKSOWIm8Wba96wyrQD8Nr0kLhlZPdcTK3ofmZemde4wj7I0BOdre7k
RXuJVfeKH2JShBKzwkCX44ofR5GmdFrS+LFjKBC4swm4VndAoiaYecb+3yXuPuWg
f9RhD1FLPD+M2uFwdNjCaKH5wQzpoeJ/u1U8dgbuak7MkogwTZq9TwtImoS1mKPV
+3PBV2HdKFZ1E66HjucMUQkQdYhMvI35ezzUIkgfKtzra7tEscszcTJGr61K8Yzo
dDqs5xoic4DSMPclQsciOzsSrZYuxsN2B6ogtzVJV+mSSeh2FnIxZyuWfoqjx5RW
Ir9qS34BIbIjMt/kmkRtWVtd9QCgHJvGeJeNkP+byKq0rxFROV7Z+2et1VsRnTKa
G73VululycslaVNVJ1zgyjbLiGH7HrfQy+4W+9OmTN6SpdTi3/UGVN4unUu0kzCq
gc7dGtxRcw1PcOnlthYhGXmy5okLdWTK1au8CcEYof/UVKGFPP0UJAOyh9OktwID
AQABo0IwQDAOBgNVHQ8BAf8EBAMCAYYwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4E
FgQUu//KjiOfT5nK2+JopqUVJxce2Q4wDQYJKoZIhvcNAQEMBQADggIBAB/Kzt3H
vqGf2SdMC9wXmBFqiN495nFWcrKeGk6c1SuYJF2ba3uwM4IJvd8lRuqYnrYb/oM8
0mJhwQTtzuDFycgTE1XnqGOtjHsB/ncw4c5omwX4Eu55MaBBRTUoCnGkJE+M3DyC
B19m3H0Q/gxhswWV7uGugQ+o+MePTagjAiZrHYNSVc61LwDKgEDg4XSsYPWHgJ2u
NmSRXbBoGOqKYcl3qJfEycel/FVL8/B/uWU9J2jQzGv6U53hkRrJXRqWbTKH7QMg
yALOWr7Z6v2yTcQvG99fevX4i8buMTolUVVnjWQye+mew4K6Ki3pHrTgSAai/Gev
HyICc/sgCq+dVEuhzf9gR7A/Xe8bVr2XIZYtCtFenTgCR2y59PYjJbigapordwj6
xLEokCZYCDzifqrXPW+6MYgKBesntaFJ7qBFVHvmJ2WZICGoo7z7GJa7Um8M7YNR
TOlZ4iBgxcJlkoKM8xAfDoqXvneCbT+PHV28SSe9zE8P4c52hgQjxcCMElv924Sg
JPFI/2R80L5cFtHvma3AH/vLrrw4IgYmZNralw4/KBVEqE8AyvCazM90arQ+POuV
7LXTWtiBmelDGDfrs7vRWGJB82bSj6p4lVQgw1oudCvV0b4YacCs1aTPObpRhANl
6WLAYv7YTVWW4tAR+kg0Eeye7QUd5MjWHYbL
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIICCTCCAY6gAwIBAgINAgPluILrIPglJ209ZjAKBggqhkjOPQQDAzBHMQswCQYD
VQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEUMBIG
A1UEAxMLR1RTIFJvb3QgUjMwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAwMDAw
WjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2Vz
IExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjMwdjAQBgcqhkjOPQIBBgUrgQQAIgNi
AAQfTzOHMymKoYTey8chWEGJ6ladK0uFxh1MJ7x/JlFyb+Kf1qPKzEUURout736G
jOyxfi//qXGdGIRFBEFVbivqJn+7kAHjSxm65FSWRQmx1WyRRK2EE46ajA2ADDL2
4CejQjBAMA4GA1UdDwEB/wQEAwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQW
BBTB8Sa6oC2uhYHP0/EqEr24Cmf9vDAKBggqhkjOPQQDAwNpADBmAjEA9uEglRR7
VKOQFhG/hMjqb2sXnh5GmCCbn9MN2azTL818+FsuVbu/3ZL3pAzcMeGiAjEA/Jdm
ZuVDFhOD3cffL74UOO0BzrEXGhF16b0DjyZ+hOXJYKaV11RZt+cRLInUue4X
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIICCTCCAY6gAwIBAgINAgPlwGjvYxqccpBQUjAKBggqhkjOPQQDAzBHMQswCQYD
VQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEUMBIG
A1UEAxMLR1RTIFJvb3QgUjQwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAwMDAw
WjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2Vz
IExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjQwdjAQBgcqhkjOPQIBBgUrgQQAIgNi
AATzdHOnaItgrkO4NcWBMHtLSZ37wWHO5t5GvWvVYRg1rkDdc/eJkTBa6zzuhXyi
QHY7qca4R9gq55KRanPpsXI5nymfopjTX15YhmUPoYRlBtHci8nHc8iMai/lxKvR
HYqjQjBAMA4GA1UdDwEB/wQEAwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQW
BBSATNbrdP9JNqPV2Py1PsVq8JQdjDAKBggqhkjOPQQDAwNpADBmAjEA6ED/g94D
9J+uHXqnLrmvT/aDHQ4thQEd0dlq7A/Cr8deVl5c1RxYIigL9zC2L7F8AjEA8GE8
p/SgguMh1YQdc4acLa/KNJvxn7kjNuK8YAOdgLOaVsjh4rsUecrNIdSUtUlD
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIIDdTCCAl2gAwIBAgILBAAAAAABFUtaw5QwDQYJKoZIhvcNAQEFBQAwVzELMAkG
A1UEBhMCQkUxGTAXBgNVBAoTEEdsb2JhbFNpZ24gbnYtc2ExEDAOBgNVBAsTB1Jv
b3QgQ0ExGzAZBgNVBAMTEkdsb2JhbFNpZ24gUm9vdCBDQTAeFw05ODA5MDExMjAw
MDBaFw0yODAxMjgxMjAwMDBaMFcxCzAJBgNVBAYTAkJFMRkwFwYDVQQKExBHbG9i
YWxTaWduIG52LXNhMRAwDgYDVQQLEwdSb290IENBMRswGQYDVQQDExJHbG9iYWxT
aWduIFJvb3QgQ0EwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQDaDuaZ
jc6j40+Kfvvxi4Mla+pIH/EqsLmVEQS98GPR4mdmzxzdzxtIK+6NiY6arymAZavp
xy0Sy6scTHAHoT0KMM0VjU/43dSMUBUc71DuxC73/OlS8pF94G3VNTCOXkNz8kHp
1Wrjsok6Vjk4bwY8iGlbKk3Fp1S4bInMm/k8yuX9ifUSPJJ4ltbcdG6TRGHRjcdG
snUOhugZitVtbNV4FpWi6cgKOOvyJBNPc1STE4U6G7weNLWLBYy5d4ux2x8gkasJ
U26Qzns3dLlwR5EiUWMWea6xrkEmCMgZK9FGqkjWZCrXgzT/LCrBbBlDSgeF59N8
9iFo7+ryUp9/k5DPAgMBAAGjQjBAMA4GA1UdDwEB/wQEAwIBBjAPBgNVHRMBAf8E
BTADAQH/MB0GA1UdDgQWBBRge2YaRQ2XyolQL30EzTSo//z9SzANBgkqhkiG9w0B
AQUFAAOCAQEA1nPnfE920I2/7LqivjTFKDK1fPxsnCwrvQmeU79rXqoRSLblCKOz
yj1hTdNGCbM+w6DjY1Ub8rrvrTnhQ7k4o+YviiY776BQVvnGCv04zcQLcFGUl5gE
38NflNUVyRRBnMRddWQVDf9VMOyGj/8N7yy5Y0b2qvzfvGn9LhJIZJrglfCm7ymP
AbEVtQwdpf5pLGkkeB6zpxxxYu7KyJesF12KwvhHhm4qxFYxldBniYUr+WymXUad
DKqC5JlR3XC321Y9YeRq4VzW9v493kHMB65jUr9TU/Qr6cf9tveCX4XSQRjbgbME
HMUfpIBvFSDJ3gyICh3WZlXi/EjJKSZp4A==
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIIDjjCCAnagAwIBAgIQAzrx5qcRqaC7KGSxHQn65TANBgkqhkiG9w0BAQsFADBh
MQswCQYDVQQGEwJVUzEVMBMGA1UEChMMRGlnaUNlcnQgSW5jMRkwFwYDVQQLExB3
d3cuZGlnaWNlcnQuY29tMSAwHgYDVQQDExdEaWdpQ2VydCBHbG9iYWwgUm9vdCBH
MjAeFw0xMzA4MDExMjAwMDBaFw0zODAxMTUxMjAwMDBaMGExCzAJBgNVBAYTAlVT
MRUwEwYDVQQKEwxEaWdpQ2VydCBJbmMxGTAXBgNVBAsTEHd3dy5kaWdpY2VydC5j
b20xIDAeBgNVBAMTF0RpZ2lDZXJ0IEdsb2JhbCBSb290IEcyMIIBIjANBgkqhkiG
9w0BAQEFAAOCAQ8AMIIBCgKCAQEAuzfNNNx7a8myaJCtSnX/RrohCgiN9RlUyfuI
2/Ou8jqJkTx65qsGGmvPrC3oXgkkRLpimn7Wo6h+4FR1IAWsULecYxpsMNzaHxmx
1x7e/dfgy5SDN67sH0NO3Xss0r0upS/kqbitOtSZpLYl6ZtrAGCSYP9PIUkY92eQ
q2EGnI/yuum06ZIya7XzV+hdG82MHauVBJVJ8zUtluNJbd134/tJS7SsVQepj5Wz
tCO7TG1F8PapspUwtP1MVYwnSlcUfIKdzXOS0xZKBgyMUNGPHgm+F6HmIcr9g+UQ
vIOlCsRnKPZzFBQ9RnbDhxSJITRNrw9FDKZJobq7nMWxM4MphQIDAQABo0IwQDAP
BgNVHRMBAf8EBTADAQH/MA4GA1UdDwEB/wQEAwIBhjAdBgNVHQ4EFgQUTiJUIBiV
5uNu5g/6+rkS7QYXjzkwDQYJKoZIhvcNAQELBQADggEBAGBnKJRvDkhj6zHd6mcY
1Yl9PMWLSn/pvtsrF9+wX3N3KjITOYFnQoQj8kVnNeyIv/iPsGEMNKSuIEyExtv4
NeF22d+mQrvHRAiGfzZ0JFrabA0UWTW98kndth/Jsw1HKj2ZL7tcu7XUIOGZX1NG
Fdtom/DzMNU+MeKNhJ7jitralj41E6Vf8PlwUHBHQRFXGU7Aj64GxJUTFy8bJZ91
8rGOmaFvE7FBcf6IKshPECBV1/MUReXgRPTqh5Uykw7+U0b6LJ3/iyK5S9kJRaTe
pLiaWN0bfVKfjllDiIGknibVb63dDcY3fe0Dkhvld1927jyNxF1WW6LZZm6zNTfl
MrY=
-----END CERTIFICATE-----
)PEM";

// =====================================
//             ULTRASONIC
// =====================================
#define TRIG1 18
#define ECHO1 19
#define TRIG2 25
#define ECHO2 26

// =====================================
//              MPU6050
// =====================================
#define MPU_ADDR 0x68

// =====================================
//           MICROPHONE 1
// =====================================
#define MIC1_WS 33
#define MIC1_SCK 32
#define MIC1_SD 27

// =====================================
//           MICROPHONE 2
// =====================================
#define MIC2_WS 12
#define MIC2_SCK 13
#define MIC2_SD 23

// Vibration motor (active HIGH transistor driver)
#define MOTOR_PIN 14
#define MOTOR2_PIN 16

// =====================================
//       AUDIO TEST SETTINGS
// =====================================
static const uint32_t AUDIO_SAMPLE_RATE = 16000;
static const uint32_t AUDIO_SECONDS = 2;
static const uint32_t AUDIO_SAMPLE_COUNT = AUDIO_SAMPLE_RATE * AUDIO_SECONDS;
static const char* MULTIPART_BOUNDARY = "----VisionGuideBoundary7MA4YWxkTrZu0gW";

float readDistance(int trigPin, int echoPin) {
  digitalWrite(trigPin, LOW);
  delayMicroseconds(3);
  digitalWrite(trigPin, HIGH);
  delayMicroseconds(10);
  digitalWrite(trigPin, LOW);

  long duration = pulseIn(echoPin, HIGH, 30000);
  if (duration == 0) return -1;
  return duration * 0.0343 / 2;
}

String getStatus(float distance) {
  if (distance < 0) return "NO ECHO";
  if (distance < 50) return "DANGER";
  if (distance <= 100) return "WARNING";
  return "SAFE";
}

bool setupMic(i2s_port_t port, int ws, int sck, int sd) {
  i2s_config_t config = {
    .mode = (i2s_mode_t)(I2S_MODE_MASTER | I2S_MODE_RX),
    .sample_rate = 16000,
    .bits_per_sample = I2S_BITS_PER_SAMPLE_32BIT,
    .channel_format = I2S_CHANNEL_FMT_ONLY_LEFT,
    .communication_format = I2S_COMM_FORMAT_STAND_I2S,
    .intr_alloc_flags = ESP_INTR_FLAG_LEVEL1,
    .dma_buf_count = 8,
    .dma_buf_len = 256,
    .use_apll = false,
    .tx_desc_auto_clear = false,
    .fixed_mclk = 0
  };

  i2s_pin_config_t pins = {
    .bck_io_num = sck,
    .ws_io_num = ws,
    .data_out_num = I2S_PIN_NO_CHANGE,
    .data_in_num = sd
  };

  esp_err_t result = i2s_driver_install(port, &config, 0, NULL);
  if (result != ESP_OK) {
    Serial.printf("I2S%d Install Failed: %d\n", port, result);
    return false;
  }

  result = i2s_set_pin(port, &pins);
  if (result != ESP_OK) {
    Serial.printf("I2S%d Pin Setup Failed: %d\n", port, result);
    return false;
  }

  i2s_zero_dma_buffer(port);
  Serial.printf("Microphone %d Started!\n", port);
  return true;
}

int readMic(i2s_port_t port) {
  int32_t samples[256];
  size_t bytesRead = 0;

  esp_err_t result = i2s_read(
    port, samples, sizeof(samples), &bytesRead, 100 / portTICK_PERIOD_MS);

  if (result != ESP_OK || bytesRead == 0) return -1;

  int count = bytesRead / sizeof(int32_t);
  int64_t sum = 0;
  for (int i = 0; i < count; i++) {
    int32_t sample = samples[i] >> 14;
    sum += abs(sample);
  }
  return sum / count;
}

// Experimental fall detection: independent MPU sampling task.
portMUX_TYPE fallMux = portMUX_INITIALIZER_UNLOCKED;
int16_t motion[6] = {};
bool motionValid = false;
uint32_t fallEvent = 0;
uint32_t sentFallEvent = 0;
bool fallSignalHigh = false;
bool mic1Ready = false;
portMUX_TYPE distanceMux = portMUX_INITIALIZER_UNLOCKED;
float distance1 = -1, distance2 = -1;

void sendSensorData(
  float d1, float d2,
  int ax, int ay, int az,
  int gx, int gy, int gz,
  int sound1, int sound2) {
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("WiFi disconnected!");
    return;
  }

  HTTPClient http;
  WiFiClientSecure client;
  client.setCACert(ROOT_CA);
  if (!http.begin(client, SERVER_URL)) return;
  http.setConnectTimeout(3000);
  http.setTimeout(3000);
  http.addHeader("X-API-Key", BASIRA_API_KEY);
  http.addHeader("Content-Type", "application/json");

  String payload = "{";
  payload += "\"sensor1_cm\":" + String(d1, 2) + ",";
  payload += "\"sensor2_cm\":" + String(d2, 2) + ",";
  payload += "\"ax\":" + String(ax) + ",";
  payload += "\"ay\":" + String(ay) + ",";
  payload += "\"az\":" + String(az) + ",";
  payload += "\"gx\":" + String(gx) + ",";
  payload += "\"gy\":" + String(gy) + ",";
  payload += "\"gz\":" + String(gz) + ",";
  payload += "\"sound_level1\":" + String(sound1) + ",";
  payload += "\"sound_level2\":" + String(sound2) + ",";
  uint32_t event;
  portENTER_CRITICAL(&fallMux);
  event = fallEvent;
  portEXIT_CRITICAL(&fallMux);
  bool signal = !fallSignalHigh && event != sentFallEvent;
  payload += String("\"fall_event\":") + (signal ? "true" : "false");
  payload += "}";

  int httpCode = http.POST(payload);
  if (httpCode >= 200 && httpCode < 300) {
    fallSignalHigh = signal;
    if (signal) sentFallEvent++;
  }
  Serial.print("Server Response: ");
  Serial.println(httpCode);
  if (httpCode > 0) Serial.println(http.getString());
  else Serial.println(http.errorToString(httpCode));
  http.end();
}

void appendLE16(std::vector<uint8_t>& out, uint16_t value) {
  out.push_back(value & 0xFF);
  out.push_back((value >> 8) & 0xFF);
}

void appendLE32(std::vector<uint8_t>& out, uint32_t value) {
  out.push_back(value & 0xFF);
  out.push_back((value >> 8) & 0xFF);
  out.push_back((value >> 16) & 0xFF);
  out.push_back((value >> 24) & 0xFF);
}

void appendWavHeader(std::vector<uint8_t>& out, uint32_t dataSize) {
  out.insert(out.end(), { 'R', 'I', 'F', 'F' });
  appendLE32(out, 36 + dataSize);
  out.insert(out.end(), { 'W', 'A', 'V', 'E' });
  out.insert(out.end(), { 'f', 'm', 't', ' ' });
  appendLE32(out, 16);  // PCM fmt chunk size
  appendLE16(out, 1);   // PCM format
  appendLE16(out, 1);   // Mono
  appendLE32(out, AUDIO_SAMPLE_RATE);
  appendLE32(out, AUDIO_SAMPLE_RATE * 2);  // byte rate
  appendLE16(out, 2);                      // block align
  appendLE16(out, 16);                     // bits per sample
  out.insert(out.end(), { 'd', 'a', 't', 'a' });
  appendLE32(out, dataSize);
}

// Run only when the user sends 'r' in Serial Monitor.
// It records one 2-second clip from MIC1 and posts it to /mic/wake.
String recordAndUploadAudio(uint32_t seconds, const String& url) {

  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("Wi-Fi disconnected.");
    return "";
  }

  const uint32_t sampleCount = 16000 * seconds;
  const String boundary = MULTIPART_BOUNDARY;

  String partHeader = "--" + boundary + "\r\n";
  partHeader += "Content-Disposition: form-data; name=\"audio\"; filename=\"microphone.wav\"\r\n";
  partHeader += "Content-Type: audio/wav\r\n\r\n";

  String ending = "\r\n--" + boundary + "--\r\n";

  std::vector<uint8_t> wavHeader;
  appendWavHeader(wavHeader, sampleCount * 2);

  size_t contentLength =
    partHeader.length() + wavHeader.size() + sampleCount * 2 + ending.length();

  String host = "basira-backend-aiab.onrender.com";

  if (!url.startsWith("https://" + host + "/")) {
    Serial.println("Invalid server URL.");
    return "";
  }

  String path = url.substring(8 + host.length());

  WiFiClientSecure client;

  client.setCACert(ROOT_CA);
  client.setTimeout(60000);
  client.setHandshakeTimeout(15);

  Serial.print("Free heap: ");
  Serial.println(ESP.getFreeHeap());

  Serial.println("Connecting to BASIRA server...");

  if (!client.connect(host.c_str(), 443)) {
    Serial.println("HTTPS connection failed.");
    client.stop();
    return "";
  }

  Serial.println("HTTPS connected.");

  auto sendAll = [&](const uint8_t* data, size_t length) -> bool {
    size_t sent = 0;
    unsigned long lastProgress = millis();

    while (sent < length) {

      if (!client.connected()) {
        return false;
      }

      size_t written = client.write(
        data + sent,
        length - sent);

      if (written > 0) {
        sent += written;
        lastProgress = millis();
      } else {
        if (millis() - lastProgress > 10000) {
          return false;
        }
        delay(1);
      }
    }

    return true;
  };

  String requestHeader = "POST " + path + " HTTP/1.1\r\n";

  requestHeader += "Host: " + host + "\r\n";
  requestHeader += "X-API-Key: ";
  requestHeader += BASIRA_API_KEY;
  requestHeader += "\r\n";

  requestHeader += "Content-Type: multipart/form-data; boundary=";
  requestHeader += boundary + "\r\n";

  requestHeader += "Content-Length: ";
  requestHeader += String(contentLength);
  requestHeader += "\r\n";

  requestHeader += "Connection: close\r\n\r\n";

  if (
    !sendAll(
      (const uint8_t*)requestHeader.c_str(),
      requestHeader.length())
    || !sendAll(
      (const uint8_t*)partHeader.c_str(),
      partHeader.length())
    || !sendAll(
      wavHeader.data(),
      wavHeader.size())) {
    Serial.println("Failed to send headers.");
    client.stop();
    return "";
  }

  int32_t rawSamples[256];
  uint8_t pcmBuffer[512];

  uint32_t captured = 0;

  i2s_zero_dma_buffer(I2S_NUM_0);

  Serial.println("Recording and streaming audio...");

  while (captured < sampleCount) {

    size_t bytesRead = 0;

    esp_err_t result = i2s_read(
      I2S_NUM_0,
      rawSamples,
      sizeof(rawSamples),
      &bytesRead,
      pdMS_TO_TICKS(500));

    if (result != ESP_OK || bytesRead == 0) {
      Serial.println("Microphone recording failed.");
      client.stop();
      return "";
    }

    uint32_t samplesRead =
      bytesRead / sizeof(int32_t);

    size_t pcmLength = 0;

    for (
      uint32_t i = 0;
      i < samplesRead && captured < sampleCount;
      i++) {

      int32_t amplified = rawSamples[i] >> 14;

      if (amplified > 32767) {
        amplified = 32767;
      }

      if (amplified < -32768) {
        amplified = -32768;
      }

      int16_t pcm = (int16_t)amplified;

      pcmBuffer[pcmLength++] =
        (uint8_t)(pcm & 0xFF);

      pcmBuffer[pcmLength++] =
        (uint8_t)((pcm >> 8) & 0xFF);

      captured++;
    }

    if (!sendAll(pcmBuffer, pcmLength)) {
      Serial.println("Audio streaming failed.");
      client.stop();
      return "";
    }
  }

  if (!sendAll(
        (const uint8_t*)ending.c_str(),
        ending.length())) {

    Serial.println("Failed to finish upload.");
    client.stop();
    return "";
  }

  Serial.println("Recording and upload finished.");
  Serial.println("Waiting for AI response...");

  unsigned long startTime = millis();

  while (!client.available()) {

    if (!client.connected() || millis() - startTime > 60000) {

      Serial.println("Server response timeout.");
      client.stop();
      return "";
    }

    delay(10);
  }

  String statusLine = client.readStringUntil('\n');
  statusLine.trim();

  Serial.println(statusLine);

  String response = "";
  bool headersFinished = false;
  bool chunked = false;
  int contentSize = -1;

  while (client.connected() || client.available()) {

    String line = client.readStringUntil('\n');
    line.trim();

    if (line.length() == 0) {
      headersFinished = true;
      break;
    }

    line.toLowerCase();

    if (line.startsWith("transfer-encoding:") && line.indexOf("chunked") >= 0) {
      chunked = true;
    }

    if (line.startsWith("content-length:")) {
      contentSize = line.substring(15).toInt();
    }
  }

  if (headersFinished) {

    if (chunked) {

      while (true) {

        String chunkLine = client.readStringUntil('\n');
        chunkLine.trim();

        unsigned long chunkSize =
          strtoul(chunkLine.c_str(), nullptr, 16);

        if (chunkSize == 0) {
          break;
        }

        for (unsigned long i = 0; i < chunkSize; i++) {

          char c;

          if (client.readBytes(&c, 1) != 1) {
            Serial.println("Incomplete server response.");
            client.stop();
            return "";
          }

          response += c;
        }

        client.readStringUntil('\n');
      }

    } else if (contentSize >= 0) {

      for (int i = 0; i < contentSize; i++) {

        char c;

        if (client.readBytes(&c, 1) != 1) {
          Serial.println("Incomplete server response.");
          client.stop();
          return "";
        }

        response += c;
      }

    } else {

      response = client.readString();
    }
  }

  client.stop();

  Serial.println(response);

  if (!statusLine.startsWith("HTTP/1.1 200 ") && !statusLine.startsWith("HTTP/1.0 200 ")) {

    Serial.println("Audio upload failed.");
    return "";
  }

  return response;
}

void recordAndSendWakeTest() {



  String wakeResponse = recordAndUploadAudio(2, WAKE_URL);

  wakeResponse.replace(" ", "");
  wakeResponse.replace("\n", "");
  wakeResponse.replace("\r", "");
  wakeResponse.replace("\t", "");

  if (wakeResponse.indexOf("\"wake_detected\":true") >= 0) {

    Serial.println("Wake word detected!");

    delay(1000);

    Serial.println("Ask your question now!");

    String answer = recordAndUploadAudio(
      3,
      "https://basira-backend-aiab.onrender.com/voice");

    Serial.println("AI Response:");
    Serial.println(answer);

  } else {

    Serial.println("Wake word not detected.");
  }
}

void fallTask(void* parameter) {
  bool lowG = false;
  uint32_t lowAt = 0, lastFall = 0;
  TickType_t tick = xTaskGetTickCount();
  for (;;) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(0x3B);
    if (Wire.endTransmission(false) == 0 &&
        Wire.requestFrom(MPU_ADDR, 14, true) == 14) {
      int16_t v[7];
      for (int i = 0; i < 7; i++) {
        int hi = Wire.read();
        int lo = Wire.read();
        v[i] = (int16_t)((hi << 8) | lo);
      }
      float x = v[0] / 16384.0f, y = v[1] / 16384.0f, z = v[2] / 16384.0f;
      float g = sqrtf(x*x + y*y + z*z);
      uint32_t now = millis();
      if (lowG && now - lowAt > 1000) lowG = false;
      if (g < 0.5f && !lowG) { lowG = true; lowAt = now; }
      bool detected = lowG && g > 1.8f && (lastFall == 0 || now - lastFall > 30000);
      if (detected) { lowG = false; lastFall = now; }
      portENTER_CRITICAL(&fallMux);
      motion[0]=v[0]; motion[1]=v[1]; motion[2]=v[2];
      motion[3]=v[4]; motion[4]=v[5]; motion[5]=v[6];
      motionValid = true;
      if (detected) { fallEvent++; }
      portEXIT_CRITICAL(&fallMux);
      if (detected) Serial.println("POSSIBLE FALL DETECTED");
    } else {
      lowG = false;
      portENTER_CRITICAL(&fallMux);
      motionValid = false;
      portEXIT_CRITICAL(&fallMux);
    }
    vTaskDelayUntil(&tick, pdMS_TO_TICKS(20));
  }
}


void distanceTask(void* parameter) {
  for (;;) {
    float a = readDistance(TRIG1, ECHO1);
    digitalWrite(MOTOR_PIN, a >= 0 && a < 50 ? HIGH : LOW);
    vTaskDelay(pdMS_TO_TICKS(60));
    float b = readDistance(TRIG2, ECHO2);
    digitalWrite(MOTOR2_PIN, b >= 0 && b < 50 ? HIGH : LOW);
    portENTER_CRITICAL(&distanceMux);
    distance1 = a; distance2 = b;
    portEXIT_CRITICAL(&distanceMux);
    vTaskDelay(pdMS_TO_TICKS(60));
  }
}

const int16_t ADPCM_STEP_TABLE[89] = {
  7, 8, 9, 10, 11, 12, 13, 14, 16, 17,
  19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
  50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
  130, 143, 157, 173, 190, 209, 230, 253,
  279, 307, 337, 371, 408, 449, 494, 544,
  598, 658, 724, 796, 876, 963, 1060, 1166,
  1282, 1411, 1552, 1707, 1878, 2066,
  2272, 2499, 2749, 3024, 3327, 3660,
  4026, 4428, 4871, 5358, 5894, 6484,
  7132, 7845, 8630, 9493, 10442, 11487,
  12635, 13899, 15289, 16818, 18500,
  20350, 22385, 24623, 27086, 29794, 32767
};

const int8_t ADPCM_INDEX_TABLE[16] = {
  -1, -1, -1, -1, 2, 4, 6, 8,
  -1, -1, -1, -1, 2, 4, 6, 8
};

uint8_t encodeADPCMSample(
    int16_t sample,
    int &predictor,
    int &index
) {
  int step = ADPCM_STEP_TABLE[index];
  int diff = (int)sample - predictor;

  uint8_t code = 0;

  if (diff < 0) {
    code = 8;
    diff = -diff;
  }

  int delta = step >> 3;

  if (diff >= step) {
    code |= 4;
    diff -= step;
    delta += step;
  }

  if (diff >= (step >> 1)) {
    code |= 2;
    diff -= step >> 1;
    delta += step >> 1;
  }

  if (diff >= (step >> 2)) {
    code |= 1;
    delta += step >> 2;
  }

  if (code & 8) {
    predictor -= delta;
  } else {
    predictor += delta;
  }

  if (predictor > 32767) predictor = 32767;
  if (predictor < -32768) predictor = -32768;

  index += ADPCM_INDEX_TABLE[code];

  if (index < 0) index = 0;
  if (index > 88) index = 88;

  return code;
}

void checkHybridSession() {

  if (!mic1Ready || WiFi.status() != WL_CONNECTED) return;

  static String lastSession;

  HTTPClient http;
  WiFiClientSecure client;

  client.setCACert(ROOT_CA);

  if (!http.begin(client,
      "https://basira-backend-aiab.onrender.com/mic/session/latest")) {
    return;
  }

  http.setConnectTimeout(3000);
  http.setTimeout(3000);
  http.addHeader("X-API-Key", BASIRA_API_KEY);

  uint32_t requested = millis();

  int code = http.GET();

  String body = code == 200 ? http.getString() : String();

  uint32_t received = millis();

  http.end();
  client.stop();

  if (code != 200) return;

  JsonDocument doc;

  if (deserializeJson(doc, body)) return;

  if (strcmp(doc["status"] | "", "ready") != 0) return;

  String id = doc["session_id"] | "";

  double serverTime = doc["server_time"].as<double>();
  double startAt = doc["start_at"].as<double>();

  int seconds = doc["duration"] | 0;

  if (id.length() != 36 ||
      id == lastSession ||
      seconds < 1 ||
      seconds > 3 ||
      serverTime <= 0) {
    return;
  }

  for (unsigned i = 0; i < id.length(); i++) {
    char c = id[i];

    if (!isxdigit((unsigned char)c) && c != '-') {
      return;
    }
  }

  double waitMs =
      (startAt - serverTime) * 1000.0 -
      (received - requested) / 2.0;

  if (waitMs < 100 || waitMs > 30000) return;

  uint32_t target = received + (uint32_t)waitMs;

  uint32_t samples = AUDIO_SAMPLE_RATE * seconds;

  String boundary = MULTIPART_BOUNDARY;

  String prefix =
      "--" + boundary +
      "\r\nContent-Disposition: form-data; "
      "name=\"audio\"; filename=\"glasses.adpcm\"\r\n"
      "Content-Type: application/octet-stream\r\n\r\n";

  String suffix = "\r\n--" + boundary + "--\r\n";

  size_t compressedSize = samples / 2;

  size_t total =
      prefix.length() +
      4 +
      compressedSize +
      suffix.length();

  uint8_t* packet = (uint8_t*)malloc(total);

  if (!packet) {
    Serial.println("Hybrid: insufficient RAM");
    return;
  }

  memcpy(packet, prefix.c_str(), prefix.length());

  size_t offset = prefix.length();

  // Compressed audio identifier
  memcpy(packet + offset, "BAS1", 4);

  offset += 4;

  // =====================================
  //          ADPCM INITIAL STATE
  // =====================================

  int predictor = 0;
  int index = 0;

  uint8_t packedByte = 0;
  bool highNibble = true;

  uint32_t captured = 0;

  int32_t raw[256];

  // =====================================
  //         SYNCHRONIZED RECORDING
  // =====================================

  if ((int32_t)(target - millis()) <= 0) {
    Serial.println("Hybrid: missed scheduled start");
    free(packet);
    return;
  }

  i2s_stop(I2S_NUM_0);

  while ((int32_t)(target - millis()) > 0) {
    delay(1);
  }

  lastSession = id;

  bool ok = i2s_start(I2S_NUM_0) == ESP_OK;

  uint32_t started = millis();

  Serial.println("Hybrid: recording compressed audio");

  while (ok && captured < samples) {

    size_t bytes = 0;

    if (millis() - started >
        (uint32_t)seconds * 1000 + 1500) {

      Serial.println("Hybrid: recording timeout");

      ok = false;
      break;
    }

    if (i2s_read(
          I2S_NUM_0,
          raw,
          sizeof(raw),
          &bytes,
          pdMS_TO_TICKS(200)) != ESP_OK || !bytes) {

      Serial.println("Hybrid: I2S read failed");

      ok = false;
      break;
    }

    for (size_t i = 0;
         i < bytes / sizeof(int32_t) &&
         captured < samples;
         i++, captured++) {

      int32_t v = raw[i] >> 14;

      if (v > 32767) v = 32767;
      if (v < -32768) v = -32768;

      uint8_t encoded = encodeADPCMSample(
          (int16_t)v,
          predictor,
          index
      );

      // High nibble first, compatible with audioop
      if (highNibble) {

        packedByte = encoded << 4;
        highNibble = false;

      } else {

        packedByte |= encoded & 0x0F;

        packet[offset++] = packedByte;

        highNibble = true;
      }
    }
  }

  Serial.printf("Captured samples: %u / %u\n",
                captured, samples);

  Serial.printf("Recording time: %u ms\n",
                millis() - started);

  // =====================================
  //          UPLOAD AFTER RECORDING
  // =====================================

  if (ok && captured == samples &&
      offset == prefix.length() + 4 + compressedSize) {

    memcpy(packet + offset,
           suffix.c_str(),
           suffix.length());

    Serial.println("Hybrid: compression successful");

    Serial.printf("Compressed audio: %u bytes\n",
                  (unsigned int)compressedSize);

    Serial.printf("Free heap before upload: %u\n",
                  ESP.getFreeHeap());

    Serial.printf("Largest free block: %u\n",
                  ESP.getMaxAllocHeap());

    String url =
        "https://basira-backend-aiab.onrender.com/mic/session/" +
        id +
        "/upload?source=glasses";

    HTTPClient upload;
    WiFiClientSecure secure;

    secure.setCACert(ROOT_CA);

    if (upload.begin(secure, url)) {

      upload.setConnectTimeout(5000);
      upload.setTimeout(15000);

      upload.addHeader("X-API-Key", BASIRA_API_KEY);

      upload.addHeader(
          "Content-Type",
          "multipart/form-data; boundary=" + boundary
      );

      int result = upload.POST(packet, total);

      Serial.printf("Hybrid upload HTTP: %d\n", result);

      if (result > 0) {

        Serial.println(upload.getString());

      } else {

        Serial.print("Upload error: ");
        Serial.println(upload.errorToString(result));

        char sslError[256] = {};

        secure.lastError(sslError, sizeof(sslError));

        Serial.print("SSL error: ");
        Serial.println(sslError);
      }

      upload.end();
    }

    secure.stop();

  } else {

    Serial.println("Hybrid: compressed recording failed");
  }

  free(packet);

  Serial.printf("Free heap after upload: %u\n",
                ESP.getFreeHeap());
}

void setup() {
  pinMode(MOTOR_PIN, OUTPUT);
  digitalWrite(MOTOR_PIN, LOW);
  pinMode(MOTOR2_PIN, OUTPUT);
  digitalWrite(MOTOR2_PIN, LOW);
  Serial.begin(115200);
  delay(300);

  pinMode(TRIG1, OUTPUT);
  pinMode(ECHO1, INPUT);
  pinMode(TRIG2, OUTPUT);
  pinMode(ECHO2, INPUT);
  digitalWrite(TRIG1, LOW);
  digitalWrite(TRIG2, LOW);

  Wire.begin(21, 22);
  Wire.beginTransmission(MPU_ADDR);
  Wire.write(0x6B);
  Wire.write(0x00);
  byte mpuError = Wire.endTransmission();
  if (mpuError == 0) {
    Wire.beginTransmission(MPU_ADDR);
    Wire.write(0x1C);
    Wire.write(0x00); // +/-2g range
    if (Wire.endTransmission() == 0) {
      Serial.println("MPU6050 Connected!");
      if (xTaskCreate(fallTask, "fall", 4096, nullptr, 2, nullptr) != pdPASS)
        Serial.println("Fall task failed to start!");
    } else Serial.println("MPU6050 range setup failed!");
  }
  else Serial.println("MPU6050 Connection Failed!");

  mic1Ready = setupMic(I2S_NUM_0, MIC1_WS, MIC1_SCK, MIC1_SD);
  // MIC2 disabled until repaired; wiring unchanged.
  if (xTaskCreate(distanceTask, "distance", 4096, nullptr, 2, nullptr) != pdPASS)
    Serial.println("Distance task failed to start!");
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  configTime(0, 0, "pool.ntp.org", "time.google.com");

  Serial.println();
  Serial.println("================================");
  Serial.println("       VISIONGUIDE STARTED");
  Serial.println("Type r in Serial Monitor to record a 2-second wake-word test.");
  Serial.println("================================");
}

void loop() {
  static uint32_t lastPoll = 0, lastSensors = 0;
  if (WiFi.status() == WL_CONNECTED && time(nullptr) >= 1700000000) {
    if (millis() - lastPoll >= 500) {
      checkHybridSession();
      lastPoll = millis();
    }
    if (millis() - lastSensors >= 2000) {
      float d1, d2;
      int16_t m[6];
      portENTER_CRITICAL(&distanceMux);
      d1 = distance1; d2 = distance2;
      portEXIT_CRITICAL(&distanceMux);
      portENTER_CRITICAL(&fallMux);
      memcpy(m, motion, sizeof(m));
      portEXIT_CRITICAL(&fallMux);
      int sound1 = mic1Ready ? readMic(I2S_NUM_0) : -1;
      sendSensorData(d1, d2, m[0], m[1], m[2], m[3], m[4], m[5], sound1, -1);
      lastSensors = millis();
    }
  }
  // Explicit manual wake test only; no periodic ambient uploads.
  if (Serial.available() && Serial.read() == 'r' && mic1Ready && time(nullptr) >= 1700000000) {
    recordAndSendWakeTest();
  }
  delay(20);
}

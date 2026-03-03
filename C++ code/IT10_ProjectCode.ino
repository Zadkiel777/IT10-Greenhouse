#include <SoftwareSerial.h>
#include <DHT.h>

// PIN DEFINITIONS
#define DHT_PIN    2    // DHT11 Data Pin
#define BUZZER     8    // Piezo Buzzer
#define LED_ALERT  13   // Built-in LED
#define BT_RX      10   // Arduino RX <- HC-05 TX
#define BT_TX      11   // Arduino TX -> HC-05 RX

// SYSTEM CONFIGURATION
#define DHT_TYPE       DHT11
#define READ_INTERVAL  2000  // Sensor read every 2 seconds
#define SEND_INTERVAL  1000  // Bluetooth transmit every 1 second
#define FAST_BEEP      200   // Critical Heat beep speed (ms)
#define SLOW_BEEP      800   // Warning Cold beep speed (ms)

DHT dht(DHT_PIN, DHT_TYPE);
SoftwareSerial bluetooth(BT_RX, BT_TX);

// STATUS CODES
// 0 = SAFE ZONE
// 1 = CRITICAL HEAT
// 2 = WARNING COLD
// 3 = SENSOR ERROR
int status = 0;

const char* statusText[] = {
  "SAFE ZONE",
  "CRITICAL HEAT",
  "WARNING COLD",
  "SENSOR ERROR"
};

// PLANT PROFILES
struct PlantProfile {
  const char* name;
  float maxTemp;
  float minTemp;
};

PlantProfile profiles[] = {
  {"Waling-waling", 35.0, 15.0},  // Profile A (index 0)
  {"Durian",         32.0, 22.0},  // Profile B (index 1)
  {"Mangosteen",     30.0, 20.0}   // Profile C (index 2)
};

// STATE VARIABLES
int currentProfile = 0;
float currentTemp = 0.0;
float currentHumidity = 0.0;
unsigned long lastReadTime = 0;
unsigned long lastSendTime = 0;
unsigned long lastBeepTime = 0;
bool buzzerState = false;
bool isMuted = false;

void setup() {
  pinMode(BUZZER, OUTPUT);
  pinMode(LED_ALERT, OUTPUT);
  digitalWrite(BUZZER, LOW);
  digitalWrite(LED_ALERT, LOW);

  Serial.begin(9600);
  bluetooth.begin(9600);
  dht.begin();

  // Startup message
  Serial.println(F("================================"));
  Serial.println(F("Greenhouse Monitor v1.0 - ONLINE"));
  Serial.print(F("Active Profile: "));
  Serial.println(profiles[currentProfile].name);
  Serial.println(F("================================"));

  // --- NEW STARTUP TONE: Professional 3-note ascending chime ---
  tone(BUZZER, 1046, 100); // Note: C6
  delay(120);
  tone(BUZZER, 1318, 100); // Note: E6
  delay(120);
  tone(BUZZER, 1568, 150); // Note: G6
  delay(200);
  noTone(BUZZER);
}

void loop() {
  checkBluetooth();
  readSensor();
  evaluateConditions();
  controlOutputs();
  sendData();
}

// STEP 1: Check for incoming Bluetooth commands
void checkBluetooth() {
  if (bluetooth.available()) {
    char command = bluetooth.read();
    switch (command) {
      case 'A': case 'a':
        currentProfile = 0;
        confirmSelection();
        break;
      case 'B': case 'b':
        currentProfile = 1;
        confirmSelection();
        break;
      case 'C': case 'c':
        currentProfile = 2;
        confirmSelection();
        break;
      case 'X': case 'x':
        isMuted = true;
        Serial.println(F(">>> COMMAND RECEIVED: MUTE ALARM"));
        break;
      case 'Y': case 'y':
        isMuted = false;
        Serial.println(F(">>> COMMAND RECEIVED: UNMUTE ALARM"));
        break;
      default:
        break;  // Ignore unknown commands
    }
  }
}

// Profile switch confirmation
void confirmSelection() {
  status = 0;  // Reset to SAFE ZONE
  digitalWrite(LED_ALERT, LOW);

  // --- NEW PROFILE SWITCH TONE: High-pitched double blip ---
  tone(BUZZER, 2093, 50);  // High C7
  delay(70);
  tone(BUZZER, 2637, 50);  // High E7
  delay(70);
  noTone(BUZZER);

  // Serial debug output
  Serial.print(F("Profile switched: "));
  Serial.print(profiles[currentProfile].name);
  Serial.print(F(" (Max:"));
  Serial.print(profiles[currentProfile].maxTemp, 0);
  Serial.print(F(" Min:"));
  Serial.print(profiles[currentProfile].minTemp, 0);
  Serial.println(F(")"));
}

// STEP 2: Read DHT11 sensor (non-blocking, every 2 seconds)
void readSensor() {
  unsigned long now = millis();
  if (now - lastReadTime < READ_INTERVAL) return;
  lastReadTime = now;

  float t = dht.readTemperature();
  float h = dht.readHumidity();

  // NaN Fail-Safe: sensor disconnected or malfunctioning
  if (isnan(t) || isnan(h)) {
    status = 3;  // SENSOR ERROR
    Serial.println(F("SENSOR ERROR: NaN reading"));
    return;
  }

  currentTemp = t;
  currentHumidity = h;
}

// STEP 3: Compare temperature against active profile limits
void evaluateConditions() {
  if (status == 3) return;  // Skip if sensor error

  PlantProfile &p = profiles[currentProfile];

  if (currentTemp > p.maxTemp) {
    status = 1;  // CRITICAL HEAT
  } else if (currentTemp < p.minTemp) {
    status = 2;  // WARNING COLD
  } else {
    status = 0;  // SAFE ZONE
  }
}

// STEP 4: Control buzzer and LED based on status
void controlOutputs() {
  unsigned long now = millis();

  if (status == 0) {
    // SAFE ZONE: everything off and reset mute
    isMuted = false;
    digitalWrite(LED_ALERT, LOW);
    noTone(BUZZER);
    buzzerState = false;
    return;
  }

  // Handle beeping logic only if NOT muted
  if (!isMuted) {
    if (status == 1) {
      // CRITICAL HEAT: LED ON, fast beeping
      digitalWrite(LED_ALERT, HIGH);
      if (now - lastBeepTime >= FAST_BEEP) {
        lastBeepTime = now;
        buzzerState = !buzzerState;
        if (buzzerState) tone(BUZZER, 2000, 100);
      }
    }
    else if (status == 2) {
      // WARNING COLD: LED OFF, slow beeping
      digitalWrite(LED_ALERT, LOW);
      if (now - lastBeepTime >= SLOW_BEEP) {
        lastBeepTime = now;
        buzzerState = !buzzerState;
        if (buzzerState) tone(BUZZER, 800, 300);
      }
    }
    else if (status == 3) {
      // SENSOR ERROR: LED ON, error tone
      digitalWrite(LED_ALERT, HIGH);
      if (now - lastBeepTime >= 1000) {
        lastBeepTime = now;
        tone(BUZZER, 500, 500);
      }
    }
  } else {
    // MUTED: Keep visual alerts but stop audio
    noTone(BUZZER);
    if (status == 1 || status == 3) digitalWrite(LED_ALERT, HIGH);
    else digitalWrite(LED_ALERT, LOW);
  }
}

// STEP 5: Send data via Bluetooth (every 1 second)
void sendData() {
  unsigned long now = millis();
  if (now - lastSendTime < SEND_INTERVAL) return;
  lastSendTime = now;

  PlantProfile &p = profiles[currentProfile];

  // Bluetooth output: TEMP,HUMID,STATUS,PLANT,MAX,MIN,MUTED
  bluetooth.print(currentTemp, 1);
  bluetooth.print(",");
  bluetooth.print(currentHumidity, 1);
  bluetooth.print(",");
  bluetooth.print(statusText[status]);
  bluetooth.print(",");
  bluetooth.print(p.name);
  bluetooth.print(",");
  bluetooth.print(p.maxTemp, 1);
  bluetooth.print(",");
  bluetooth.print(p.minTemp, 1);
  bluetooth.print(",");
  bluetooth.println(isMuted ? "1" : "0");

  // Serial Monitor debug output
  Serial.print(F("T:"));
  Serial.print(currentTemp, 1);
  Serial.print(F("C H:"));
  Serial.print(currentHumidity, 1);
  Serial.print(F("% | "));
  Serial.print(statusText[status]);
  Serial.print(F(" | "));
  Serial.println(p.name);
}
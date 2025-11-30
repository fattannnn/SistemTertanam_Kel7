#include <Arduino.h>
#include <WiFi.h>
#include <Firebase_ESP_Client.h>

// --- LIBRARY SENSOR ---
#include <DHT.h>
#include <Wire.h>
#include <Adafruit_Sensor.h>
#include <Adafruit_TSL2561_U.h>

// ==========================================
// 1. KONFIGURASI KONEKSI (WIFI & FIREBASE)
// ==========================================
#define WIFI_SSID "router"      // <--- GANTI INI
#define WIFI_PASSWORD "pakeajagapapa"    // <--- GANTI INI

// API Key & URL dari Project "magchine-v1" Anda
#define API_KEY "AIzaSyBM8nuvresgQcjK1O0GeW2vB-hu4yP2hgQ"
#define DATABASE_URL "https://magchine-v1-default-rtdb.asia-southeast1.firebasedatabase.app/"

// ==========================================
// 2. KONFIGURASI PIN & SENSOR
// ==========================================
#define DHTPIN 4
#define DHTTYPE DHT22
#define TRIG_PIN 12
#define ECHO_PIN 14
const int NH3_PIN = 34; // ADC Pin

// Objek Sensor
DHT dht(DHTPIN, DHTTYPE);
Adafruit_TSL2561_Unified tsl = Adafruit_TSL2561_Unified(TSL2561_ADDR_FLOAT, 12345);

// Objek Firebase
FirebaseData fbDO;
FirebaseAuth auth;
FirebaseConfig config;

// Variabel Status
bool signupOK = false;
unsigned long sendDataPrevMillis = 0;
const unsigned long READ_INTERVAL = 10000UL; // Kirim setiap 10 detik

// ==========================================
// 3. VARIABEL KALIBRASI (Dari Kode Referensi Anda)
// ==========================================

// --- JSN-SR04T ---
float maxDist = 45.0; // cm (kosong)
float minDist = 22.0; // cm (penuh)
const int DIST_SAMPLES = 5;
float distBuffer[DIST_SAMPLES];
int distIdx = 0;
bool distInit = false;

// --- NH3 ---
int RAW_CLEAN = 300;  
int RAW_HIGH  = 1500; 
float nh3Smooth = 0.0;
float nh3Alpha = 0.2;

// ==========================================
// 4. FUNGSI HELPER (LOGIKA SENSOR)
// ==========================================

// --- Helper JSN: Baca Sekali ---
float readDistanceOnce() {
  digitalWrite(TRIG_PIN, LOW); delayMicroseconds(2);
  digitalWrite(TRIG_PIN, HIGH); delayMicroseconds(20);
  digitalWrite(TRIG_PIN, LOW);
  long duration = pulseIn(ECHO_PIN, HIGH, 40000); // timeout 40ms
  if (duration == 0) return -1.0;
  return duration * 0.0343 / 2.0;
}

// --- Helper JSN: Moving Average ---
float readDistanceAvg() {
  float d = readDistanceOnce();
  if (d < 0) return -1.0; // Skip bad reading

  distBuffer[distIdx] = d;
  distIdx = (distIdx + 1) % DIST_SAMPLES;

  // Init buffer logic
  if (!distInit) {
    bool full = true;
    for (int i=0; i<DIST_SAMPLES; i++) if (distBuffer[i]==0) { full=false; break; }
    if (full) distInit = true;
    else return d; 
  }

  // Hitung rata-rata
  float s=0; int c=0;
  for (int i=0; i<DIST_SAMPLES; i++) { 
    if (distBuffer[i]>0) { s+=distBuffer[i]; c++; } 
  }
  if (c==0) return -1.0;
  return s/c;
}

// --- Helper JSN: Konversi Persen ---
float distanceToPercent(float d) {
  if (d < 0) return -1.0;
  if (d < minDist) d = minDist;
  if (d > maxDist) d = maxDist;
  float p = (maxDist - d) / (maxDist - minDist) * 100.0;
  if (p < 0) p = 0;
  if (p > 100) p = 100;
  return p;
}

// --- Helper NH3: Smoothing & Persen ---
float readNH3Percent() {
  int raw = analogRead(NH3_PIN);
  if (nh3Smooth == 0.0) nh3Smooth = raw;
  nh3Smooth = nh3Alpha * raw + (1 - nh3Alpha) * nh3Smooth;

  float p = (nh3Smooth - RAW_CLEAN) * 100.0 / (RAW_HIGH - RAW_CLEAN);
  if (p < 0) p = 0;
  if (p > 100) p = 100;
  return p;
}

// --- Helper Firebase Token ---
// Diperlukan untuk kestabilan library
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"

// ==========================================
// 5. SETUP
// ==========================================
void setup() {
  Serial.begin(9600); // Gunakan 115200 agar cepat
  delay(1000);
  Serial.println("\n== MAGCHINE V1 STARTING ==");

  // --- SETUP WIFI ---
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Menghubungkan WiFi");
  while (WiFi.status() != WL_CONNECTED) {
    Serial.print("."); delay(300);
  }
  Serial.println("\nTerhubung! IP: ");
  Serial.println(WiFi.localIP());

  // --- SETUP FIREBASE ---
  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;
  
  if (Firebase.signUp(&config, &auth, "", "")){
    Serial.println("Firebase Auth OK");
    signupOK = true;
  } else {
    Serial.printf("Firebase Error: %s\n", config.signer.signupError.message.c_str());
  }

  config.token_status_callback = tokenStatusCallback;
  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);

  // --- SETUP SENSOR ---
  // 1. DHT
  dht.begin();
  
  // 2. JSN
  pinMode(TRIG_PIN, OUTPUT);
  pinMode(ECHO_PIN, INPUT);
  digitalWrite(TRIG_PIN, LOW);
  // Init buffer JSN
  for (int i=0; i<DIST_SAMPLES; i++) distBuffer[i]=0;

  // 3. TSL2561
  Wire.begin(21, 22);
  if (!tsl.begin()) {
    Serial.println("ERROR: TSL2561 tidak terdeteksi! Cek kabel.");
  } else {
    tsl.enableAutoRange(true);
    tsl.setIntegrationTime(TSL2561_INTEGRATIONTIME_13MS);
  }

  // 4. ADC (NH3)
  analogReadResolution(12);
}

// ==========================================
// 6. LOOP UTAMA
// ==========================================
void loop() {
  // Jalankan setiap 10 detik (sesuai READ_INTERVAL)
  // Syarat: Firebase siap, Signup OK, dan Waktu terpenuhi
  if (Firebase.ready() && signupOK && (millis() - sendDataPrevMillis > READ_INTERVAL || sendDataPrevMillis == 0)) {
    sendDataPrevMillis = millis();
    
    Serial.println("\n--- MENGAMBIL DATA SENSOR ---");

    // 1. BACA DHT
    float h = dht.readHumidity();
    float t = dht.readTemperature();
    if (isnan(h) || isnan(t)) { t = 0; h = 0; Serial.println("DHT Error"); }
    
    // 2. BACA JSN (Jarak & Persen)
    float distCm = readDistanceAvg();
    float distPersen = distanceToPercent(distCm);
    
    // 3. BACA TSL (Lux)
    sensors_event_t event;
    tsl.getEvent(&event);
    float lux = event.light;
    
    // 4. BACA NH3
    float nh3Pct = readNH3Percent();

    // --- PRINT SERIAL (DEBUG) ---
    Serial.printf("Suhu: %.1f C | Hum: %.1f %%\n", t, h);
    Serial.printf("Jarak: %.1f cm | Isi: %.1f %%\n", distCm, distPersen);
    Serial.printf("Cahaya: %.1f lux\n", lux);
    Serial.printf("Amonia: %.1f %%\n", nh3Pct);

    // --- KIRIM KE FIREBASE ---
    Serial.println("-> Mengirim ke Firebase...");
    
    // Gunakan setFloat agar terbaca sebagai angka di Database
    Firebase.RTDB.setFloat(&fbDO, "/monitoring/suhu", t);
    Firebase.RTDB.setFloat(&fbDO, "/monitoring/kelembaban", h);
    
    // Jarak (Kirim CM dan Persen agar fleksibel)
    if (distCm > 0) {
      Firebase.RTDB.setFloat(&fbDO, "/monitoring/jarak_cm", distCm);
      Firebase.RTDB.setFloat(&fbDO, "/monitoring/jarak_persen", distPersen);
    }
    
    Firebase.RTDB.setFloat(&fbDO, "/monitoring/cahaya_lux", lux);
    Firebase.RTDB.setFloat(&fbDO, "/monitoring/amonia_persen", nh3Pct);
    
    Serial.println("-> Selesai.");
  }
}

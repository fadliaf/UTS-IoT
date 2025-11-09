#include <WiFi.h>
#include <PubSubClient.h>
#include <DHT.h>
#include <ArduinoJson.h>

// --- KONFIGURASI JARINGAN ---
const char* ssid = "YOUR_SSID";
const char* password = "YOUR_PASSWORD";

// --- KONFIGURASI PIN HARDWARE ---
#define DHT_PIN 33    
#define DHT_TYPE DHT11  
#define RELAY_PIN 13    
#define LDR_PIN 34      

// --- KONFIGURASI MQTT ---
const char* mqtt_server = "broker.mqtt.cool";
const char* mqtt_topic_publish = "UTS-pemrograman-iot/fadli/data";
const char* mqtt_topic_subscribe = "UTS-pemrograman-iot/fadli/control";
const char* mqtt_client_id = "esp32-fadli-uts-client"; 

// --- Inisialisasi Library ---
WiFiClient espClient;
PubSubClient client(espClient);
DHT dht(DHT_PIN, DHT_TYPE);

long lastMsgTime = 0;   
int lampState = LOW;    

void setup() {
  Serial.begin(115200);
  Serial.println("Booting...");

  pinMode(RELAY_PIN, OUTPUT);
  digitalWrite(RELAY_PIN, lampState);
  dht.begin();

  // Mulai koneksi WiFi & MQTT
  setup_wifi();
  client.setServer(mqtt_server, 1883);
  client.setCallback(mqtt_callback); 
}

void loop() {
  if (!client.connected()) {
    reconnect_mqtt();
  }
  client.loop();

  long now = millis();
  if (now - lastMsgTime > 5000) { 
    lastMsgTime = now;
    publishMqttData();
  }
}

// --- FUNGSI KONEKSI ---
void setup_wifi() {
  delay(10);
  Serial.println();
  Serial.print("Connecting to ");
  Serial.println(ssid);

  WiFi.begin(ssid, password);

  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }

  Serial.println("");
  Serial.println("WiFi connected");
  Serial.print("IP address: ");
  Serial.println(WiFi.localIP());
}

void reconnect_mqtt() {
  while (!client.connected()) {
    Serial.print("Attempting MQTT connection...");
    if (client.connect(mqtt_client_id)) {
      Serial.println("connected");
      client.subscribe(mqtt_topic_subscribe);
      Serial.print("Subscribed to: ");
      Serial.println(mqtt_topic_subscribe);
    } else {
      Serial.print("failed, rc=");
      Serial.print(client.state());
      Serial.println(" try again in 5 seconds");
      delay(5000);
    }
  }
}

// --- FUNGSI SENSOR & KONTROL ---
void mqtt_callback(char* topic, byte* payload, unsigned int length) {
  Serial.print("Message arrived [");
  Serial.print(topic);
  Serial.print("] ");

  String message = "";
  for (int i = 0; i < length; i++) {
    message += (char)payload[i];
  }
  Serial.println(message);

  if (String(topic) == mqtt_topic_subscribe) {
    
    // Logika kontrol relay
    if (message == "ON") {
      digitalWrite(RELAY_PIN, HIGH);
      lampState = HIGH;
      Serial.println("Kontrol: Lampu Dihidupkan (ON)");
    } else if (message == "OFF") {
      digitalWrite(RELAY_PIN, LOW);
      lampState = LOW;
      Serial.println("Kontrol: Lampu Dimatikan (OFF)");
    }
  }
}

// Fungsi untuk membaca semua sensor dan mengirim data ke MQTT
void publishMqttData() {
  float h = dht.readHumidity();
  float t = dht.readTemperature();

  if (isnan(h) || isnan(t)) {
    Serial.println("Failed to read from DHT sensor!");
    return; 
  }

  int ldrRaw = analogRead(LDR_PIN);
  
  // Konversi ke persentase (0-100%).
  // Kita balik: 4095 (sangat gelap) jadi 0%, 0 (sangat terang) jadi 100%.
  // Sesuaikan (0, 4095) jika LDR Anda terbalik.
  int kecerahan = map(ldrRaw, 4095, 0, 0, 100);

  StaticJsonDocument<256> doc;
  
  doc["suhu"] = t;
  doc["kelembaban"] = h;
  doc["kecerahan"] = kecerahan;
  doc["status_lampu"] = (lampState == HIGH) ? "1" : "0";

  char output[128];
  serializeJson(doc, output);

  client.publish(mqtt_topic_publish, output);
  
  Serial.print("Publishing message: ");
  Serial.println(output);
}
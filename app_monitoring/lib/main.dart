import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

// --- KONFIGURASI ---
// GANTI DENGAN IP PC ANDA (dari ipconfig)
const String API_URL = 'http://192.168.2.22:3000/summary';

const String MQTT_BROKER = 'broker.mqtt.cool';
const String MQTT_TOPIC = 'UTS-pemrograman-iot/fadli/data';
const String MQTT_CONTROL_TOPIC = 'UTS-pemrograman-iot/fadli/control';
// --------------------

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UTS IoT Dashboard',
      debugShowCheckedModeBanner: false, // Menghilangkan banner DEBUG
      theme: ThemeData(
        primarySwatch: Colors.blue,
        visualDensity: VisualDensity.adaptivePlatformDensity,
        fontFamily: 'Inter',
      ),
      home: const DashboardPage(),
    );
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late MqttServerClient client;

  // --- Variabel untuk Data ---

  // 1. Data Real-time (dari MQTT)
  String suhuLive = "Menunggu...";
  String humidLive = "Menunggu...";
  String kecerahanLive = "Menunggu...";
  String lampuLive = "Menunggu...";
  String rawJsonMqtt = "Belum ada pesan..."; // Simpan payload MQTT mentah untuk debug
  String statusMqtt = "Menghubungkan ke MQTT...";

  // 2. Data Agregat (dari API)
  Map<String, dynamic>? summaryData;
  String statusApi = "Loading data...";
  String rawJsonApi = "Belum ada data API..."; // <-- [DIKEMBALIKAN] Variabel untuk JSON API mentah

  @override
  void initState() {
    super.initState();
    // Jalankan kedua koneksi saat halaman dibuka
    _connectMqtt();
    _fetchSummaryApi();
  }

  // --- BAGIAN 1: KONEKSI HTTP API (Soal 2.a) ---
  Future<void> _fetchSummaryApi() async {
    setState(() {
      statusApi = "Mengambil data agregat...";
    });
    try {
      final response = await http.get(Uri.parse(API_URL));
      if (response.statusCode == 200) {
        // SUKSES
        setState(() {
          rawJsonApi = response.body; // <-- [DIKEMBALIKAN] Simpan JSON mentah
          summaryData = json.decode(response.body);
          statusApi = "Data Agregat (dari API):";
        });
      } else {
        // Gagal
        setState(() {
          rawJsonApi = "Gagal memuat: ${response.statusCode}"; // <-- [DIKEMBALIKAN] Simpan pesan error
          statusApi =
              "Gagal mengambil data API (Error: ${response.statusCode})";
        });
      }
    } catch (e) {
      // Gagal (kemungkinan IP salah atau server backend mati)
      setState(() {
        rawJsonApi = "Error: ${e.toString()}"; // <-- [DIKEMBALIKAN] Simpan pesan error
        statusApi = "Error API: ${e.toString()}. Pastikan IP $API_URL benar.";
      });
    }
  }

  // --- BAGIAN 2: KONEKSI MQTT (Soal 2.b) ---
  void _connectMqtt() {
    // Client ID harus unik setiap kali konek
    String clientId = 'flutter_client_${DateTime.now().millisecondsSinceEpoch}';

    client = MqttServerClient(MQTT_BROKER, clientId);
    client.port = 1883; // Port MQTT standar
    client.logging(on: true);
    client.keepAlivePeriod = 30;

    client.onConnected = _onMqttConnected;
    client.onDisconnected = _onMqttDisconnected;
    client.onSubscribed = (topic) => print('Subscribed to $topic');
    client.onSubscribeFail = (topic) => print('Failed to subscribe $topic');

    try {
      setState(() {
        statusMqtt = 'Menghubungkan ke ${MQTT_BROKER}';
      });
      client.connect();
    } catch (e) {
      print('Exception: $e');
      client.disconnect();
    }
  }

  void _onMqttConnected() {
    setState(() {
      statusMqtt = "MQTT Terhubung. Menunggu data...";
    });
    print('MQTT Terhubung.');

    // Subscribe ke topic
    client.subscribe(MQTT_TOPIC, MqttQos.atLeastOnce);

    // Listener utama untuk semua pesan masuk
    client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final MqttPublishMessage recMess = c[0].payload as MqttPublishMessage;
      final String payload = MqttPublishPayload.bytesToStringAsString(
        recMess.payload.message,
      );

      print('MQTT Message received: $payload');

      // Simpan payload mentah agar bisa dilihat di UI untuk debugging
      setState(() {
        rawJsonMqtt = payload;
      });

      // (Soal 2.a) Melakukan PARSING pada platform aplikasi
      try {
        // Bersihkan payload dari karakter invisible
        String cleanPayload = payload.trim();

        // Hapus BOM jika ada
        if (cleanPayload.isNotEmpty && cleanPayload.codeUnitAt(0) == 0xFEFF) {
          cleanPayload = cleanPayload.substring(1);
        }

        print('Clean payload: $cleanPayload');

        final data = json.decode(cleanPayload);
        // Update tampilan (UI)
        setState(() {
          suhuLive = data['suhu']?.toString() ?? 'N/A';
          humidLive = data['kelembaban']?.toString() ?? 'N/A';
          lampuLive = data['status_lampu']?.toString() ?? 'N/A';
          kecerahanLive = data['kecerahan']?.toString() ?? 'N/A';
          statusMqtt = "Data Real-time (dari MQTT):";
        });

        print(
          '✓ Data berhasil diparsing: suhu=$suhuLive, humid=$humidLive, lampu=$lampuLive, kecerahan=$kecerahanLive',
        );
      } catch (e) {
        print('✗ Gagal parsing JSON MQTT: $e');
        print('Raw payload yang error: "$payload"');
      }
    });
  }

  void _onMqttDisconnected() {
    setState(() {
      statusMqtt = 'Koneksi MQTT terputus.';
    });
    print('MQTT Terputus.');
  }

  // --- [TAMBAHAN] BAGIAN 3: FUNGSI PUBLISH KONTROL ---
  void _publishControlMessage(String command) {
    // Cek koneksi SEBELUM publish
    // Pengecekan ini penting
    if (client.connectionStatus!.state == MqttConnectionState.connected) {
      final builder = MqttClientPayloadBuilder();
      builder.addString(command); // Perintah "ON" atau "OFF"

      client.publishMessage(
        MQTT_CONTROL_TOPIC,
        MqttQos.atLeastOnce,
        builder.payload!,
      );

      print('MQTT Published to $MQTT_CONTROL_TOPIC: $command');
    } else {
      // Ini adalah error yang mungkin muncul jika switch ditekan terlalu cepat
      print('✗ Gagal publish: MQTT tidak terhubung.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Koneksi MQTT terputus. Tidak dapat mengirim perintah.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
  // -----------------------------------------------------------

  // ... (Fungsi helper _get...Color/Icon/Text tidak berubah) ...
  Color _getTemperatureColor(String temperature) {
    try {
      double temp = double.tryParse(temperature) ?? 0;
      if (temp < 20) return Colors.blue;
      if (temp < 30) return Colors.green;
      if (temp < 40) return Colors.orange;
      return Colors.red;
    } catch (e) {
      return Colors.grey;
    }
  }

  Color _getHumidityColor(String humidity) {
    try {
      double hum = double.tryParse(humidity) ?? 0;
      if (hum < 30) return Colors.orange;
      if (hum < 70) return Colors.green;
      return Colors.blue;
    } catch (e) {
      return Colors.grey;
    }
  }

  Color _getLampColor(String status) {
    String statusLower = status.toLowerCase();
    if (statusLower.contains('hidup') ||
        statusLower.contains('on') ||
        statusLower == '1') {
      return Colors.green;
    } else if (statusLower.contains('mati') ||
        statusLower.contains('off') ||
        statusLower == '0') {
      return Colors.red;
    } else {
      return Colors.grey;
    }
  }

  IconData _getLampIcon(String status) {
    String statusLower = status.toLowerCase();
    if (statusLower.contains('hidup') ||
        statusLower.contains('on') ||
        statusLower == '1') {
      return Icons.power;
    } else if (statusLower.contains('mati') ||
        statusLower.contains('off') ||
        statusLower == '0') {
      return Icons.power_off;
    } else {
      return Icons.help_outline;
    }
  }

  String _getLampText(String status) {
    String statusLower = status.toLowerCase();
    if (statusLower.contains('hidup') ||
        statusLower.contains('on') ||
        statusLower == '1') {
      return 'HIDUP';
    } else if (statusLower.contains('mati') ||
        statusLower.contains('off') ||
        statusLower == '0') {
      return 'MATI';
    } else {
      return status;
    }
  }

  Color _getBrightnessColor(String brightness) {
    try {
      double bright = double.tryParse(brightness) ?? 0;
      if (bright < 25) return Colors.indigo[300]!; // Gelap
      if (bright < 75) return Colors.amber[600]!; // Sedang
      return Colors.yellow[400]!; // Terang
    } catch (e) {
      return Colors.grey;
    }
  }

  // [DIHAPUS] Fungsi _getStatsJson() dan _getMaxDataJson()

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      appBar: AppBar(
        // ... (AppBar Anda tidak berubah) ...
        title: const Text(
          'Dashboard IoT',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        backgroundColor: Colors.blue[700],
        elevation: 4,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // --- KARTU DATA REAL-TIME (MQTT) ---
            Card(
              // ... (Card MQTT tidak berubah) ...
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ... (Row Judul "Data Real-time" tidak berubah) ...
                    Row(
                      children: [
                        Icon(Icons.sensors, color: Colors.blue[700], size: 24),
                        const SizedBox(width: 8),
                        const Text(
                          "Data Real-time Sensor",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // ... (Container Suhu tidak berubah) ...
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _getTemperatureColor(suhuLive).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _getTemperatureColor(
                            suhuLive,
                          ).withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.thermostat,
                            color: _getTemperatureColor(suhuLive),
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Suhu Sekarang",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                                Text(
                                  "$suhuLive °C",
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: _getTemperatureColor(suhuLive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ... (Container Kelembaban tidak berubah) ...
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _getHumidityColor(humidLive).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _getHumidityColor(humidLive).withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.water_drop,
                            color: _getHumidityColor(humidLive),
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Kelembaban",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                                Text(
                                  "$humidLive %",
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: _getHumidityColor(humidLive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ... (Container Kecerahan tidak berubah) ...
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _getBrightnessColor(
                          kecerahanLive,
                        ).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _getBrightnessColor(
                            kecerahanLive,
                          ).withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wb_sunny, // Icon untuk kecerahan
                            color: _getBrightnessColor(kecerahanLive),
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Kecerahan (LDR)",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                                Text(
                                  "$kecerahanLive %", // LDR dikirim 0-100%
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: _getBrightnessColor(kecerahanLive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ... (Container Lampu tidak berubah) ...
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _getLampColor(lampuLive).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _getLampColor(lampuLive).withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _getLampIcon(lampuLive),
                            color: _getLampColor(lampuLive),
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Status lampu",
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                                Text(
                                  _getLampText(lampuLive),
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: _getLampColor(lampuLive),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _getLampText(lampuLive) == 'HIDUP',
                            onChanged: (bool newValue) {
                              String command = newValue ? "ON" : "OFF";
                              _publishControlMessage(command);
                              setState(() {
                                lampuLive = newValue ? "1" : "0";
                              });
                            },
                            activeColor: Colors.green,
                            inactiveThumbColor: Colors.red[400],
                            inactiveTrackColor: Colors.red[100],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // --- KARTU DATA AGREGAT (API) ---
            Card(
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.analytics,
                              color: Colors.purple[700],
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              "Data Statistik",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: Icon(Icons.refresh, color: Colors.blue[700]),
                          onPressed: _fetchSummaryApi,
                          tooltip: "Refresh Data",
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (summaryData != null)
                      _buildApiData()
                    else
                      Container(
                        padding: const EdgeInsets.all(40),
                        child: Column(
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 16),
                            Text(
                              statusApi,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey[600]),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20), 

            // --- [DIUBAH] KARTU DEBUG INFO ---
            Card(
              elevation: 2,
              color: Colors.grey[850], // Warna gelap untuk info debug
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.bug_report,
                            color: Colors.cyanAccent, size: 20),
                        SizedBox(width: 8),
                        Text(
                          "Debug: Raw JSON Payloads",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Teks MQTT
                    Text(
                      "Payload MQTT Terakhir:",
                      style: TextStyle(
                          color: Colors.grey[400], fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        // Gunakan SelectableText agar bisa di-copy
                        rawJsonMqtt,
                        style: const TextStyle(
                          color: Colors.lightGreenAccent,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Teks API
                    Text(
                      "Payload API Summary Terakhir:",
                      style: TextStyle(
                          color: Colors.grey[400], fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        // Tampilkan JSON API mentah
                        rawJsonApi, 
                        style: const TextStyle(
                          color: Colors.lightBlueAccent,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // --- [AKHIR KARTU DEBUG] ---
          ],
        ),
      ),
    );
  }

  // ... (Widget _buildApiData() Anda tidak berubah) ...
  Widget _buildApiData() {
    final String suhumax = summaryData?['suhumax']?.toString() ?? 'N/A';
    final String suhumin = summaryData?['suhumin']?.toString() ?? 'N/A';
    final double suhurata = summaryData?['suhurata'] ?? 0.0;

    final List<dynamic> nilaiMax =
        summaryData?['nilai_suhu_max_humid_max'] ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Statistik dalam grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.5,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            _buildStatCard(
              "Suhu Maksimum",
              "$suhumax °C",
              Icons.arrow_upward,
              Colors.red,
            ),
            _buildStatCard(
              "Suhu Minimum",
              "$suhumin °C",
              Icons.arrow_downward,
              Colors.blue,
            ),
            _buildStatCard(
              "Suhu Rata-rata",
              "${suhurata.toStringAsFixed(2)} °C",
              Icons.show_chart,
              Colors.green,
            ),
            _buildStatCard(
              "Data Points",
              "${nilaiMax.length}",
              Icons.list_alt,
              Colors.orange,
            ),
          ],
        ),

        const SizedBox(height: 20),

        const Divider(height: 1, thickness: 1),

        const SizedBox(height: 16),

        const Text(
          "Data Saat Suhu Maksimum:",
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 12),

        // Tampilkan list data
        if (nilaiMax.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Center(
              child: Text(
                "Tidak ada data tersedia",
                style: TextStyle(color: Colors.grey),
              ),
            ),
          )
        else
          ...nilaiMax.map((item) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey[200]!),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "ID: ${item['idx']}",
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "Suhu: ${item['suhu']}°C | Humid: ${item['humid']}% | Kecerahan: ${item['kecerahan']}%",
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "${item['timestamp']}",
                          style: TextStyle(
                            fontSize: 10,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
      ],
    );
  }

  // ... (Widget _buildStatCard() Anda tidak berubah) ...
  Widget _buildStatCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
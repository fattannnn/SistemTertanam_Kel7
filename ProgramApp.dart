import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';

// ==================================================================
// FUNGSI UTAMA (MAIN)
// ==================================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- BAGIAN PENTING: INISIALISASI MANUAL ---
  // Ini memperbaiki error "FirebaseOptions cannot be null"
  // Data ini diambil dari konfigurasi Firebase project "magchine-v1" Anda
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyBM8nuvresgQcjK1O0GeW2vB-hu4yP2hgQ",
      appId: "1:327146542416:web:de3609116e40bc7988c855",
      messagingSenderId: "327146542416",
      projectId: "magchine-v1",
      storageBucket: "magchine-v1.firebasestorage.app",
      // PENTING: URL Database harus ada agar data bisa dibaca
      databaseURL: "https://magchine-v1-default-rtdb.asia-southeast1.firebasedatabase.app",
    ),
  );

  runApp(const MyApp());
}

// ==================================================================
// APLIKASI ROOT
// ==================================================================
class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Magchine Monitor',
      debugShowCheckedModeBanner: false, // Hilangkan banner debug
      theme: ThemeData(
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: Colors.grey[100], // Latar belakang agak abu
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

// ==================================================================
// LAYAR DASHBOARD UTAMA
// ==================================================================
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Mengambil referensi ke folder 'monitoring' di Database
  final DatabaseReference _dbRef = FirebaseDatabase.instance.ref('monitoring');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          "Magchine Dashboard",
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        backgroundColor: Colors.blue[800],
        elevation: 5,
      ),
      // STREAM BUILDER: Mendengarkan perubahan data secara Realtime
      body: StreamBuilder(
        stream: _dbRef.onValue,
        builder: (context, AsyncSnapshot<DatabaseEvent> snapshot) {
          
          // 1. SEDANG LOADING
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 20),
                  Text("Menghubungkan ke Firebase..."),
                ],
              ),
            );
          }

          // 2. ADA ERROR
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: Text(
                  "Terjadi Error:\n${snapshot.error}",
                  style: const TextStyle(color: Colors.red),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          // 3. DATA KOSONG / NULL
          if (!snapshot.hasData || snapshot.data!.snapshot.value == null) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.inbox, size: 50, color: Colors.orange),
                  SizedBox(height: 10),
                  Text("Koneksi Berhasil, tapi Data Kosong."),
                  Text("Path: /monitoring"),
                ],
              ),
            );
          }

          // 4. DATA BERHASIL DITERIMA -> TAMPILKAN
          
          // Mengambil data sebagai Map (Dictionary)
          // Gunakan 'try-catch' atau helper function agar aman
          final data = snapshot.data!.snapshot.value as Map<dynamic, dynamic>;

          // Parsing Data (Gunakan fungsi safeParse di bawah)
          double suhu = safeParse(data['suhu']);
          double hum = safeParse(data['kelembaban']);
          double jarakCm = safeParse(data['jarak_cm']);
          double jarakPersen = safeParse(data['jarak_persen']);
          double lux = safeParse(data['cahaya_lux']);
          double amonia = safeParse(data['amonia_persen']);

          return Padding(
            padding: const EdgeInsets.all(12.0),
            child: Column(
              children: [
                const SizedBox(height: 10),
                
                // Header Status Pakan (Alert Box)
                _buildHeaderStatus(jarakPersen),
                
                const SizedBox(height: 15),
                
                // Grid Sensor (6 Kotak)
                Expanded(
                  child: GridView.count(
                    crossAxisCount: 2, // 2 kolom
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.1, // Proporsi kotak
                    children: [
                      // Kartu 1: Suhu
                      SensorCard(
                        title: "Suhu",
                        value: "${suhu.toStringAsFixed(1)}°C",
                        icon: Icons.thermostat,
                        color: Colors.orange,
                      ),
                      // Kartu 2: Kelembaban
                      SensorCard(
                        title: "Kelembaban",
                        value: "${hum.toStringAsFixed(1)}%",
                        icon: Icons.water_drop,
                        color: Colors.blue,
                      ),
                      // Kartu 3: Jarak (CM)
                      SensorCard(
                        title: "Jarak Sensor",
                        value: "${jarakCm.toStringAsFixed(0)} cm",
                        icon: Icons.space_bar,
                        color: Colors.teal,
                      ),
                      // Kartu 4: Sisa Pakan (%)
                      SensorCard(
                        title: "Sisa Pakan",
                        value: "${jarakPersen.toStringAsFixed(0)}%",
                        icon: Icons.local_gas_station,
                        // Warnanya merah jika < 20%
                        color: jarakPersen < 20 ? Colors.red : Colors.green,
                      ),
                      // Kartu 5: Cahaya
                      SensorCard(
                        title: "Cahaya",
                        value: "${lux.toStringAsFixed(0)} Lx",
                        icon: Icons.wb_sunny,
                        color: Colors.amber,
                      ),
                      // Kartu 6: Amonia
                      SensorCard(
                        title: "Amonia",
                        value: "${amonia.toStringAsFixed(1)}%",
                        icon: Icons.cloud_circle,
                        color: amonia > 50 ? Colors.red : Colors.purple,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // --- WIDGET STATUS HEADER ---
  Widget _buildHeaderStatus(double persen) {
    String text = "Aman";
    Color color = Colors.green;
    IconData icon = Icons.check_circle;

    if (persen <= 20) {
      text = "PAKAN KRITIS!";
      color = Colors.red;
      icon = Icons.warning;
    } else if (persen <= 40) {
      text = "Pakan Menipis";
      color = Colors.orange;
      icon = Icons.info;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border(left: BorderSide(color: color, width: 6)),
        boxShadow: [BoxShadow(color: Colors.grey.withOpacity(0.1), blurRadius: 10)],
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 15),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Status Pakan", style: TextStyle(color: Colors.grey[600], fontSize: 12)),
              Text(text, style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.bold)),
            ],
          ),
        ],
      ),
    );
  }

  // --- HELPER FUNCTION: PARSING DATA AMAN ---
  // Mencegah error jika data dari Firebase berupa String, Int, atau Double
  double safeParse(dynamic value) {
    try {
      if (value == null) return 0.0;
      if (value is int) return value.toDouble();
      if (value is double) return value;
      if (value is String) return double.tryParse(value) ?? 0.0;
      return 0.0;
    } catch (e) {
      return 0.0;
    }
  }
}

// ==================================================================
// WIDGET KARTU SENSOR (REUSABLE)
// ==================================================================
class SensorCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const SensorCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withOpacity(0.1),
            spreadRadius: 1,
            blurRadius: 5,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1), // Warna transparan
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: color),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(fontSize: 14, color: Colors.grey[600]),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}

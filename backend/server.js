const express = require('express');
const cors = require('cors');
const db = require('./db');
const mqtt = require('mqtt');

// --- Konfigurasi MQTT ---
const MQTT_BROKER = 'tcp://broker.mqtt.cool:1883';
const MQTT_TOPIC = 'UTS-pemrograman-iot/fadli/data';

console.log(`Mencoba terhubung ke MQTT Broker: ${MQTT_BROKER}`);

const client = mqtt.connect(MQTT_BROKER);

client.on('connect', () => {
  console.log('BERHASIL terhubung ke MQTT Broker.');
  // Subscribe ke topic Anda
  client.subscribe(MQTT_TOPIC, (err) => {
    if (!err) {
      console.log(`BERHASIL subscribe ke topic: ${MQTT_TOPIC}`);
    } else {
      console.error(`Gagal subscribe: ${err}`);
    }
  });
});

// Event listener utama: Dipanggil setiap ada pesan baru
client.on('message', async (topic, message) => {
  if (topic === MQTT_TOPIC) {
    console.log(`\nPesan diterima di topic [${topic}]:`);
    console.log(`Raw message: ${message.toString()}`);

    try {
      const data = JSON.parse(message.toString());

      const suhu = data.suhu;
      const humidity = data.kelembaban;
      const lux = data.kecerahan; 

      if (suhu == null || humidity == null || lux == null) {
        console.warn('Data tidak lengkap, diskip.');
        return;
      }

      const sql = 'INSERT INTO data_sensor (temp, hum, lux) VALUES (?, ?, ?)';
      await db.query(sql, [suhu, humidity, lux]);

      console.log(`SUKSES: Data disimpan ke DB -> suhu: ${suhu}, humid: ${humidity}, lux: ${lux}`);

    } catch (e) {
      console.error(`Gagal mem-parsing JSON atau menyimpan ke DB: ${e.message}`);
    }
  }
});

client.on('error', (err) => {
  console.error(`Koneksi MQTT Error: ${err}`);
});

const app = express();
const PORT = 3000; 

app.use(cors()); 

app.get('/summary', async (req, res) => {
  console.log('Request diterima di /summary');
  try {
    const [agregat] = await db.query(
      `SELECT
        MAX(temp) AS suhumax,
        MIN(temp) AS suhumin,
        ROUND(AVG(temp), 2) AS suhurata
       FROM data_sensor`
    );

    const [nilai_max] = await db.query(
      `SELECT
        id AS idx,
        temp AS suhu,
        hum AS humid,
        lux AS kecerahan,
        DATE_FORMAT(timestamp, '%Y-%m-%d %H:%i:%s') AS timestamp
       FROM data_sensor
       WHERE temp = (SELECT MAX(temp) FROM data_sensor)`
    );

    const [month_year] = await db.query(
      `SELECT DISTINCT
        DATE_FORMAT(timestamp, '%c-%Y') AS month_year
       FROM data_sensor
       WHERE temp = (SELECT MAX(temp) FROM data_sensor)`
    );

    const responseJSON = {
      suhumax: agregat[0].suhumax,
      suhumin: agregat[0].suhumin,
      suhurata: agregat[0].suhurata,
      nilai_suhu_max_humid_max: nilai_max, 
      month_year_max: month_year,         
    };

    // 5. Kirim sebagai response
    res.json(responseJSON);

  } catch (e) {
    console.error(`Gagal membuat summary: ${e.message}`);
    res.status(500).json({ error: 'Internal Server Error' });
  }
});

// ... (kode app.listen tetap di bawah) ...

app.listen(PORT, '0.0.0.0', () => {
  console.log(`API Server berjalan di http://0.0.0.0:${PORT}`);
  console.log(`Endpoint tersedia di http://localhost:${PORT}/summary`);
});
 // ============================================================
// Smart IoT Micro-Climate Greenhouse Monitor
// Flutter Companion App v1.0
// Team: Amorcillo, Lelis, Noseñas
// Subject: IT10 (11120) | Instructor: Lloyd Ryan Largo
// ============================================================

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:permission_handler/permission_handler.dart';

void main() => runApp(const GreenhouseApp());

class GreenhouseApp extends StatelessWidget {
  const GreenhouseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Greenhouse Monitor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        primaryColor: const Color(0xFF00796B),
      ),
      home: const MonitorScreen(),
    );
  }
}

class MonitorScreen extends StatefulWidget {
  const MonitorScreen({super.key});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  // Bluetooth State
  BluetoothConnection? _connection;
  bool _isConnected = false;
  bool _isConnecting = false;
  String _deviceName = '';

  // Sensor Data
  String _temperature = '--';
  String _humidity = '--';
  String _status = 'SAFE ZONE';
  String _plantName = '--';
  String _maxTemp = '--';
  String _minTemp = '--';
  bool _isMuted = false;

  String _dataBuffer = '';

  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  @override
  void dispose() {
    _connection?.dispose();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.location,
    ].request();
  }

  Color get _backgroundColor {
    switch (_status) {
      case 'CRITICAL HEAT':
        return const Color(0xFFB71C1C);
      case 'WARNING COLD':
        return const Color(0xFF0D47A1);
      case 'SENSOR ERROR':
        return const Color(0xFFE65100);
      default:
        return const Color(0xFF1B5E20);
    }
  }

  Future<void> _connect() async {
    List<BluetoothDevice> devices = [];
    try {
      devices = await FlutterBluetoothSerial.instance.getBondedDevices();
    } catch (e) {
      _showSnackbar('Failed to get paired devices');
      return;
    }

    if (!mounted) return;

    if (devices.isEmpty) {
      _showSnackbar('No paired devices found. Pair HC-05 first.');
      return;
    }

    BluetoothDevice? selectedDevice = await showDialog<BluetoothDevice>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Select Bluetooth Device'),
          content: SizedBox(
            width: double.maxFinite,
            height: 300,
            child: ListView.builder(
              itemCount: devices.length,
              itemBuilder: (context, index) {
                return ListTile(
                  leading: const Icon(Icons.bluetooth),
                  title: Text(devices[index].name ?? 'Unknown'),
                  subtitle: Text(devices[index].address),
                  onTap: () => Navigator.pop(context, devices[index]),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (selectedDevice == null) return;

    setState(() {
      _isConnecting = true;
    });

    try {
      BluetoothConnection conn =
          await BluetoothConnection.toAddress(selectedDevice.address);

      setState(() {
        _connection = conn;
        _isConnected = true;
        _isConnecting = false;
        _deviceName = selectedDevice.name ?? 'Unknown';
      });

      _showSnackbar('Connected to $_deviceName');

      conn.input?.listen(
        (Uint8List data) {
          String incoming = utf8.decode(data);
          _dataBuffer += incoming;

          List<String> lines = _dataBuffer.split('\n');
          // Keep the last incomplete part in the buffer
          _dataBuffer = lines.removeLast();

          for (String line in lines) {
            _processLine(line.trim());
          }
        },
      ).onDone(() {
        if (mounted) {
          setState(() {
            _isConnected = false;
            _isConnecting = false;
            _connection = null;
          });
          _showSnackbar('Connection lost');
        }
      });
    } catch (e) {
      setState(() {
        _isConnecting = false;
      });
      _showSnackbar('Connection failed. Is HC-05 on?');
    }
  }

  void _processLine(String line) {
    if (line.isEmpty) return;
    List<String> fields = line.split(',');
    // Protocol: TEMP,HUMID,STATUS,PLANT,MAX,MIN,MUTED
    if (fields.length < 6) return;

    setState(() {
      _temperature = fields[0].trim();
      _humidity = fields[1].trim();
      _status = fields[2].trim();
      _plantName = fields[3].trim();
      _maxTemp = fields[4].trim();
      _minTemp = fields[5].trim();
      if (fields.length >= 7) {
        _isMuted = fields[6].trim() == '1';
      }
    });
  }

  void _disconnect() {
    _connection?.dispose();
    _connection = null;
    setState(() {
      _isConnected = false;
      _isConnecting = false;
      _deviceName = '';
      _temperature = '--';
      _humidity = '--';
      _status = 'SAFE ZONE';
      _plantName = '--';
      _maxTemp = '--';
      _minTemp = '--';
      _dataBuffer = '';
    });
    _showSnackbar('Disconnected');
  }

  void _sendCommand(String command) {
    if (_connection != null && _isConnected) {
      try {
        _connection!.output.add(Uint8List.fromList(utf8.encode(command)));
        if (command == 'X') {
          _showSnackbar('Alarm Muted');
        } else if (command == 'Y') {
          _showSnackbar('Alarm Unmuted');
        } else {
          _showSnackbar('Selected Profile $command');
        }
      } catch (e) {
        _showSnackbar('Failed to send command');
      }
    } else {
      _showSnackbar('Not connected to device');
    }
  }

  void _showSnackbar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      color: _backgroundColor,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('🌿 Greenhouse Monitor'),
          centerTitle: true,
          backgroundColor: Colors.black26,
          elevation: 0,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildConnectionCard(),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                      child: _buildDataCard(
                          '🌡 Temperature', '$_temperature°C')),
                  const SizedBox(width: 12),
                  Expanded(
                      child:
                          _buildDataCard('💧 Humidity', '$_humidity%')),
                ],
              ),
              const SizedBox(height: 12),
              _buildStatusCard(),
              const SizedBox(height: 12),
              _buildProfileSection(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnectionCard() {
    return Card(
      color: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  _isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
                  color: _isConnected ? Colors.greenAccent : Colors.white54,
                ),
                const SizedBox(width: 8),
                Text(
                  _isConnected ? 'Connected to $_deviceName' : 'Disconnected',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (_isConnecting)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _isConnected || _isConnecting ? null : _connect,
                    icon: const Icon(Icons.search),
                    label: const Text('Connect'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: !_isConnected ? null : _disconnect,
                    icon: const Icon(Icons.close),
                    label: const Text('Disconnect'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent.withValues(alpha: 0.8),
                        foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDataCard(String label, String value) {
    return Card(
      color: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(label, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard() {
    return Card(
      color: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.info_outline, size: 20),
                const SizedBox(width: 8),
                Text(
                  'STATUS: $_status',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const Divider(height: 20, color: Colors.white24),
            _buildInfoRow(Icons.local_florist, 'Active Plant', _plantName),
            const SizedBox(height: 4),
            _buildInfoRow(Icons.straighten, 'Safe Range', '$_minTemp°C - $_maxTemp°C'),
            if (_status != 'SAFE ZONE') ...[
              const Divider(height: 20, color: Colors.white24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _sendCommand(_isMuted ? 'Y' : 'X'),
                  icon: Icon(_isMuted ? Icons.volume_up : Icons.volume_off),
                  label: Text(_isMuted ? 'UNMUTE ALARM' : 'MUTE ALARM'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white12,
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.white54),
        const SizedBox(width: 8),
        Text('$label: ', style: const TextStyle(color: Colors.white70)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildProfileSection() {
    return Card(
      color: Colors.black26,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'PLANT PROFILES',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2),
            ),
            const SizedBox(height: 12),
            _buildProfileButton('Waling-waling', '15-35°C', 'A', Icons.filter_vintage),
            const SizedBox(height: 8),
            _buildProfileButton('Durian', '22-32°C', 'B', Icons.spa),
            const SizedBox(height: 8),
            _buildProfileButton('Mangosteen', '20-30°C', 'C', Icons.grass),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileButton(String label, String range, String cmd, IconData icon) {
    bool isSelected = _plantName == label;
    return ElevatedButton(
      onPressed: () => _sendCommand(cmd),
      style: ElevatedButton.styleFrom(
        backgroundColor: isSelected ? Colors.white24 : Colors.transparent,
        side: BorderSide(color: isSelected ? Colors.white : Colors.white24),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(range, style: const TextStyle(fontSize: 12, color: Colors.white54)),
            ],
          ),
          const Spacer(),
          if (isSelected) const Icon(Icons.check_circle, color: Colors.greenAccent),
        ],
      ),
    );
  }
}
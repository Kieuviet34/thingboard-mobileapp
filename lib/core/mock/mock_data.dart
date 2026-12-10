import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:thingsboard_democloud_app/core/models/models.dart';

enum AlarmSeverityType {
  critical('Critical', Color(0xFFD12730)),
  major('Major', Color(0xFFF66716)),
  minor('Minor', Color(0xFFF2DA05)),
  warning('Warning', Color(0xFFFAA405)),
  indeterminate('Indeterminate', Color(0x61000000));

  const AlarmSeverityType(this.label, this.color);
  final String label;
  final Color color;
}

enum AlarmStatusFilter {
  active('Active'),
  cleared('Cleared'),
  acknowledged('Acknowledged'),
  unacknowledged('Unacknowledged');

  const AlarmStatusFilter(this.label);
  final String label;
}

class MockDashboard {
  const MockDashboard({
    required this.id,
    required this.title,
    required this.description,
    required this.metrics,
  });

  final String id;
  final String title;
  final String description;
  final Map<String, String> metrics;
}

class MockAlarmComment {
  const MockAlarmComment({
    required this.id,
    required this.authorName,
    required this.initials,
    required this.text,
    required this.createdTime,
    this.isSystem = false,
  });

  final String id;
  final String authorName;
  final String initials;
  final String text;
  final DateTime createdTime;
  final bool isSystem;
}

class MockAlarm {
  const MockAlarm({
    required this.id,
    required this.type,
    required this.originatorName,
    required this.severity,
    required this.isActive,
    required this.isAcknowledged,
    required this.createdTime,
    this.assigneeName,
    this.dashboardId,
    this.comments = const [],
  });

  final String id;
  final String type;
  final String originatorName;
  final AlarmSeverityType severity;
  final bool isActive;
  final bool isAcknowledged;
  final DateTime createdTime;
  final String? assigneeName;
  final String? dashboardId;
  final List<MockAlarmComment> comments;

  String get statusLabel {
    final activePart = isActive ? 'Active' : 'Cleared';
    final ackPart = isAcknowledged ? 'Acknowledged' : 'Unacknowledged';
    return '$activePart $ackPart';
  }

  MockAlarm copyWith({
    bool? isActive,
    bool? isAcknowledged,
    String? assigneeName,
    bool clearAssignee = false,
    List<MockAlarmComment>? comments,
  }) {
    return MockAlarm(
      id: id,
      type: type,
      originatorName: originatorName,
      severity: severity,
      isActive: isActive ?? this.isActive,
      isAcknowledged: isAcknowledged ?? this.isAcknowledged,
      createdTime: createdTime,
      assigneeName: clearAssignee ? null : (assigneeName ?? this.assigneeName),
      dashboardId: dashboardId,
      comments: comments ?? this.comments,
    );
  }
}

class MockDeviceProfile {
  const MockDeviceProfile({
    required this.id,
    required this.name,
    required this.activeCount,
    required this.inactiveCount,
  });

  final String id;
  final String name;
  final int activeCount;
  final int inactiveCount;
}

class MockDevice {
  const MockDevice({
    required this.id,
    required this.name,
    required this.label,
    required this.type,
    required this.active,
    required this.createdTime,
    required this.customerName,
    required this.telemetry,
    this.firmwareId,
  });

  final String id;
  final String name;
  final String label;
  final String type;
  final bool active;
  final DateTime createdTime;
  final String customerName;
  final Map<String, String> telemetry;
  final String? firmwareId;
}

class MockCustomer {
  const MockCustomer({
    required this.id,
    required this.title,
    required this.country,
    required this.city,
    required this.state,
    required this.zip,
    required this.address,
    required this.address2,
    required this.phone,
    required this.email,
    required this.createdTime,
  });

  final String id;
  final String title;
  final String country;
  final String city;
  final String state;
  final String zip;
  final String address;
  final String address2;
  final String phone;
  final String email;
  final DateTime createdTime;
}

class MockAsset {
  const MockAsset({
    required this.id,
    required this.name,
    required this.type,
    required this.label,
    required this.customerName,
    required this.createdTime,
  });

  final String id;
  final String name;
  final String type;
  final String label;
  final String customerName;
  final DateTime createdTime;
}

class MockAuditLog {
  const MockAuditLog({
    required this.id,
    required this.entityName,
    required this.entityType,
    required this.actionType,
    required this.isSuccess,
    required this.createdTime,
    required this.actionData,
    this.failureDetails,
  });

  final String id;
  final String entityName;
  final String entityType;
  final String actionType;
  final bool isSuccess;
  final DateTime createdTime;
  final Map<String, dynamic> actionData;
  final String? failureDetails;
}

class MockNotificationItem {
  const MockNotificationItem({
    required this.id,
    required this.subject,
    required this.text,
    required this.createdTime,
    this.isRead = false,
    this.severity,
    this.icon = Icons.notifications_outlined,
  });

  final String id;
  final String subject;
  final String text;
  final DateTime createdTime;
  final bool isRead;
  final AlarmSeverityType? severity;
  final IconData icon;

  MockNotificationItem copyWith({bool? isRead}) {
    return MockNotificationItem(
      id: id,
      subject: subject,
      text: text,
      createdTime: createdTime,
      isRead: isRead ?? this.isRead,
      severity: severity,
      icon: icon,
    );
  }
}

class MockUserProfile {
  const MockUserProfile({
    this.email = 'tenant@thingsboard.org',
    this.firstName = 'John',
    this.lastName = 'Doe',
    this.authority = 'Tenant Administrator',
    this.phone = '+1 415 555 0199',
    this.language = 'Tiếng Việt',
    this.unitSystem = 'Metric',
    this.homeDashboardTitle = 'Smart Office Monitoring',
    this.hideHomeDashboardToolbar = true,
  });

  final String email;
  final String firstName;
  final String lastName;
  final String authority;
  final String phone;
  final String language;
  final String unitSystem;
  final String homeDashboardTitle;
  final bool hideHomeDashboardToolbar;

  String get displayName {
    final full = '$firstName $lastName'.trim();
    return full.isEmpty ? email : full;
  }

  String get shortName {
    final f = firstName.isNotEmpty ? firstName[0].toUpperCase() : '';
    final l = lastName.isNotEmpty ? lastName[0].toUpperCase() : '';
    final combined = '$f$l';
    if (combined.isNotEmpty) return combined;
    return email.isNotEmpty ? email.substring(0, 1).toUpperCase() : 'U';
  }

  MockUserProfile copyWith({
    String? email,
    String? firstName,
    String? lastName,
    String? phone,
    String? language,
    String? unitSystem,
    String? homeDashboardTitle,
    bool? hideHomeDashboardToolbar,
  }) {
    return MockUserProfile(
      email: email ?? this.email,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      authority: authority,
      phone: phone ?? this.phone,
      language: language ?? this.language,
      unitSystem: unitSystem ?? this.unitSystem,
      homeDashboardTitle: homeDashboardTitle ?? this.homeDashboardTitle,
      hideHomeDashboardToolbar:
          hideHomeDashboardToolbar ?? this.hideHomeDashboardToolbar,
    );
  }
}

final dashboardsProvider = Provider<List<MockDashboard>>((ref) {
  return const [
    MockDashboard(
      id: 'dash-1',
      title: 'Smart Office Monitoring',
      description: 'Real-time environmental & HVAC telemetry across floors',
      metrics: {
        'Temperature': '22.4 °C',
        'Humidity': '48 %',
        'CO2 Level': '412 ppm',
        'Power Consumption': '3.8 kW',
        'Battery': '92 %',
        'rssi': '-58 dBm',
        'current_fw_version': '1.9',
        'fw_state': 'UPDATED',
      },
    ),
    MockDashboard(
      id: 'dash-2',
      title: 'Energy Metering',
      description: 'Main grid, solar inverter, and sub-meter consumption',
      metrics: {
        'Voltage': '230.8 V',
        'Current': '16.5 A',
        'Active Power': '3.81 kW',
        'Daily Energy': '68.4 kWh',
        'current_fw_version': '2.1',
        'fw_state': 'UPDATED',
      },
    ),
    MockDashboard(
      id: 'dash-3',
      title: 'Fleet Tracking',
      description: 'Live vehicle GPS coordinates, fuel levels, and speed',
      metrics: {
        'Avg Speed': '62 km/h',
        'Avg Fuel Level': '74 %',
        'batteryLevel': '68 %',
        'rssi': '-72 dBm',
        'current_fw_version': '3.0',
        'fw_state': 'UPDATED',
      },
    ),
    MockDashboard(
      id: 'dash-4',
      title: 'SmartFlood Monitoring',
      description:
          'SmartFlood water level, rate of rise, distance, and sensor diagnostics',
      metrics: {
        'water_level_cm': '59',
        'water_level_pct': '29',
        'water_distance_cm': '141',
        'rate_of_rise_cm_per_min': '0.0',
        'report_type': 'periodic',
        'temperature_c': '27.6',
        'battery_pct': '100',
        'battery_mv': '3289',
        'rssi_dbm': '-61',
        'current_fw_title': 'Test',
        'current_fw_version': '1.9',
      },
    ),
    MockDashboard(
      id: 'dash-5',
      title: 'Cold Chain Storage',
      description: 'Refrigerated warehouse zones A-D monitoring',
      metrics: {
        'Zone A Temp': '-18.5 °C',
        'Zone B Temp': '-19.1 °C',
        'Door Status': 'Closed',
        'Compressor': 'Running',
      },
    ),
    MockDashboard(
      id: 'dash-6',
      title: 'Solar Farm Overview',
      description: 'PV array generation and battery storage state of charge',
      metrics: {
        'PV Generation': '142.6 kW',
        'Battery SoC': '89 %',
        'Grid Export': '94.2 kW',
        'Inverter Temp': '41.2 °C',
      },
    ),
  ];
});

class AlarmsStateNotifier extends StateNotifier<List<MockAlarm>> {
  AlarmsStateNotifier()
    : super([
        MockAlarm(
          id: 'alarm-1',
          type: 'High Temperature',
          originatorName: 'Thermostat-Floor-3',
          severity: AlarmSeverityType.critical,
          isActive: true,
          isAcknowledged: false,
          createdTime: DateTime(2026, 11, 17, 14, 10),
          assigneeName: 'John Doe',
          dashboardId: 'dash-1',
          comments: [
            MockAlarmComment(
              id: 'c-1',
              authorName: 'System',
              initials: 'SY',
              text: 'Alarm was created by rule engine (Threshold > 30 °C)',
              createdTime: DateTime(2026, 11, 17, 14, 10),
              isSystem: true,
            ),
            MockAlarmComment(
              id: 'c-2',
              authorName: 'John Doe',
              initials: 'JD',
              text: 'Checking HVAC damper on Floor 3.',
              createdTime: DateTime(2026, 11, 17, 14, 22),
            ),
          ],
        ),
        MockAlarm(
          id: 'alarm-2',
          type: 'Low Battery Voltage',
          originatorName: 'GPS-Tracker-Van-04',
          severity: AlarmSeverityType.major,
          isActive: true,
          isAcknowledged: true,
          createdTime: DateTime(2026, 11, 17, 11, 45),
          assigneeName: 'John Doe',
          dashboardId: 'dash-3',
          comments: [
            MockAlarmComment(
              id: 'c-3',
              authorName: 'System',
              initials: 'SY',
              text: 'Alarm was acknowledged by John Doe',
              createdTime: DateTime(2026, 11, 17, 12, 0),
              isSystem: true,
            ),
          ],
        ),
        MockAlarm(
          id: 'alarm-3',
          type: 'Communication Timeout',
          originatorName: 'SmartFlood-Station-02',
          severity: AlarmSeverityType.warning,
          isActive: true,
          isAcknowledged: false,
          createdTime: DateTime(2026, 11, 16, 19, 30),
          dashboardId: 'dash-4',
        ),
        MockAlarm(
          id: 'alarm-4',
          type: 'High Humidity',
          originatorName: 'Cold-Storage-Zone-B',
          severity: AlarmSeverityType.minor,
          isActive: false,
          isAcknowledged: true,
          createdTime: DateTime(2026, 11, 15, 9, 15),
          dashboardId: 'dash-5',
        ),
        MockAlarm(
          id: 'alarm-5',
          type: 'Firmware Update Pending',
          originatorName: 'Gateway-Main-Bldg',
          severity: AlarmSeverityType.indeterminate,
          isActive: false,
          isAcknowledged: false,
          createdTime: DateTime(2026, 11, 14, 16, 0),
        ),
      ]);

  void acknowledge(String id) {
    state = [
      for (final alarm in state)
        if (alarm.id == id)
          alarm.copyWith(
            isAcknowledged: true,
            comments: [
              ...alarm.comments,
              MockAlarmComment(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                authorName: 'System',
                initials: 'SY',
                text: 'Alarm was acknowledged by John Doe',
                createdTime: DateTime.now(),
                isSystem: true,
              ),
            ],
          )
        else
          alarm,
    ];
  }

  void clear(String id) {
    state = [
      for (final alarm in state)
        if (alarm.id == id)
          alarm.copyWith(
            isActive: false,
            comments: [
              ...alarm.comments,
              MockAlarmComment(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                authorName: 'System',
                initials: 'SY',
                text: 'Alarm was cleared by John Doe',
                createdTime: DateTime.now(),
                isSystem: true,
              ),
            ],
          )
        else
          alarm,
    ];
  }

  void assign(String id, String? assigneeName) {
    state = [
      for (final alarm in state)
        if (alarm.id == id)
          alarm.copyWith(
            assigneeName: assigneeName,
            clearAssignee: assigneeName == null,
          )
        else
          alarm,
    ];
  }

  void addComment(String id, String text, String authorName, String initials) {
    if (text.trim().isEmpty) return;
    state = [
      for (final alarm in state)
        if (alarm.id == id)
          alarm.copyWith(
            comments: [
              ...alarm.comments,
              MockAlarmComment(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                authorName: authorName,
                initials: initials,
                text: text.trim(),
                createdTime: DateTime.now(),
              ),
            ],
          )
        else
          alarm,
    ];
  }
}

final alarmsProvider =
    StateNotifierProvider<AlarmsStateNotifier, List<MockAlarm>>((ref) {
      return AlarmsStateNotifier();
    });

final deviceProfilesProvider = Provider<List<MockDeviceProfile>>((ref) {
  final devices = ref.watch(devicesProvider);
  const profileDefs = [
    (id: 'dp-1', name: 'Thermostat'),
    (id: 'dp-2', name: 'Energy Meter'),
    (id: 'dp-3', name: 'GPS Tracker'),
    (id: 'dp-4', name: 'SmartFlood'),
  ];
  return [
    for (final def in profileDefs)
      MockDeviceProfile(
        id: def.id,
        name: def.name,
        activeCount: devices
            .where((d) => d.type == def.name && d.active)
            .length,
        inactiveCount: devices
            .where((d) => d.type == def.name && !d.active)
            .length,
      ),
  ];
});

final devicesProvider = Provider<List<MockDevice>>((ref) {
  return [
    MockDevice(
      id: 'dev-1',
      name: 'Thermostat-Floor-1',
      label: 'Main Lobby HVAC',
      type: 'Thermostat',
      active: true,
      createdTime: DateTime(2026, 10, 12),
      customerName: 'Acme Smart Buildings',
      firmwareId: 'ota-fw-2',
      telemetry: {
        'temperature': '21.8 °C',
        'humidity': '46 %',
        'targetTemp': '22.0 °C',
        'batteryLevel': '92 %',
        'rssi': '-58 dBm',
        'current_fw_version': '1.8',
        'fw_state': 'UPDATED',
      },
    ),
    MockDevice(
      id: 'dev-2',
      name: 'Thermostat-Floor-3',
      label: 'Server Room Adjunct',
      type: 'Thermostat',
      active: true,
      createdTime: DateTime(2026, 10, 14),
      customerName: 'Acme Smart Buildings',
      telemetry: {
        'temperature': '31.2 °C',
        'humidity': '52 %',
        'targetTemp': '21.0 °C',
        'batteryLevel': '78 %',
        'rssi': '-64 dBm',
        'current_fw_version': '1.9',
        'fw_state': 'UPDATED',
      },
    ),
    MockDevice(
      id: 'dev-3',
      name: 'Thermostat-Warehouse',
      label: 'Storage East Wing',
      type: 'Thermostat',
      active: false,
      createdTime: DateTime(2026, 9, 20),
      customerName: 'Global Cold Logistics',
      telemetry: {
        'temperature': '18.0 °C',
        'humidity': '41 %',
        'targetTemp': '18.0 °C',
        'rssi': 'Offline',
      },
    ),
    MockDevice(
      id: 'dev-4',
      name: 'EM-Main-Feeder-01',
      label: 'Substation Panel A',
      type: 'Energy Meter',
      active: true,
      createdTime: DateTime(2026, 10, 1),
      customerName: 'Metro Energy Grid',
      firmwareId: 'ota-fw-3',
      telemetry: {
        'voltage': '231.2 V',
        'current': '18.4 A',
        'power': '4.25 kW',
        'energy': '1428.5 kWh',
        'current_fw_version': '2.1',
        'fw_state': 'UPDATED',
      },
    ),
    MockDevice(
      id: 'dev-5',
      name: 'GPS-Tracker-Van-04',
      label: 'Delivery Fleet #04',
      type: 'GPS Tracker',
      active: true,
      createdTime: DateTime(2026, 10, 22),
      customerName: 'Global Cold Logistics',
      firmwareId: 'ota-fw-4',
      telemetry: {
        'latitude': '21.0168',
        'longitude': '105.7842',
        'speed': '58 km/h',
        'batteryLevel': '14 %',
        'rssi': '-76 dBm',
        'current_fw_version': '3.0',
        'fw_state': 'UPDATED',
      },
    ),
    MockDevice(
      id: 'dev-6',
      name: 'SmartFlood-Station-02',
      label: 'North Reservoir Intake',
      type: 'SmartFlood',
      active: false,
      createdTime: DateTime(2026, 8, 19),
      customerName: 'City Water Works',
      firmwareId: 'ota-fw-5',
      telemetry: {
        'battery_mv': '3289',
        'battery_pct': '100',
        'current_fw_title': 'Test',
        'current_fw_version': '1.9',
        'error_1_count': '0',
        'error_2_count': '0',
        'error_3_count': '0',
        'error_4_count': '0',
        'has_outlier': '0',
        'rate_of_rise_cm_per_min': '0.0',
        'report_type': 'periodic',
        'rssi_dbm': '-61',
        'temperature_c': '27.6',
        'valid_count': '5',
        'water_distance_cm': '141',
        'water_level_cm': '59',
        'water_level_pct': '29',
      },
    ),
    MockDevice(
      id: 'dev-7',
      name: 'Flood-Sensor-Underpass-01',
      label: 'Trung Hoa Underpass',
      type: 'SmartFlood',
      active: true,
      createdTime: DateTime(2026, 11, 2),
      customerName: 'City Water Works',
      firmwareId: 'ota-fw-5',
      telemetry: {
        'battery_mv': '3289',
        'battery_pct': '100',
        'current_fw_title': 'Test',
        'current_fw_version': '1.9',
        'error_1_count': '0',
        'error_2_count': '0',
        'error_3_count': '0',
        'error_4_count': '0',
        'has_outlier': '0',
        'rate_of_rise_cm_per_min': '2.4',
        'report_type': 'event',
        'rssi_dbm': '-61',
        'temperature_c': '27.6',
        'valid_count': '5',
        'water_distance_cm': '16',
        'water_level_cm': '184',
        'water_level_pct': '92',
      },
    ),
    MockDevice(
      id: 'dev-8',
      name: 'SmartFlood-RedRiver-03',
      label: 'Red River Bridge',
      type: 'SmartFlood',
      active: true,
      createdTime: DateTime(2026, 11, 5),
      customerName: 'City Water Works',
      firmwareId: 'ota-fw-5',
      telemetry: {
        'battery_mv': '3110',
        'battery_pct': '24',
        'current_fw_title': 'Test',
        'current_fw_version': '1.9',
        'error_1_count': '0',
        'error_2_count': '0',
        'error_3_count': '0',
        'error_4_count': '0',
        'has_outlier': '0',
        'rate_of_rise_cm_per_min': '0.8',
        'report_type': 'watch',
        'rssi_dbm': '-67',
        'temperature_c': '28.1',
        'valid_count': '5',
        'water_distance_cm': '52',
        'water_level_cm': '148',
        'water_level_pct': '74',
      },
    ),
  ];
});

final customersProvider = Provider<List<MockCustomer>>((ref) {
  return [
    MockCustomer(
      id: 'cust-1',
      title: 'Acme Smart Buildings',
      country: 'United States',
      city: 'San Francisco',
      state: 'CA',
      zip: '94105',
      address: '415 Mission Street, Suite 2400',
      address2: 'Floor 24',
      phone: '+1 415-890-2210',
      email: 'ops@acmesmartbuildings.io',
      createdTime: DateTime(2026, 6, 15),
    ),
    MockCustomer(
      id: 'cust-2',
      title: 'Global Cold Logistics',
      country: 'Germany',
      city: 'Hamburg',
      state: 'HH',
      zip: '20457',
      address: 'Am Sandtorkai 50',
      address2: 'Port Terminal B',
      phone: '+49 40 3198-0',
      email: 'fleet@globalcold.de',
      createdTime: DateTime(2026, 7, 2),
    ),
    MockCustomer(
      id: 'cust-3',
      title: 'Metro Energy Grid',
      country: 'United Kingdom',
      city: 'London',
      state: 'Greater London',
      zip: 'EC2A 4NE',
      address: '22 Bishopsgate',
      address2: '',
      phone: '+44 20 7946 0921',
      email: 'noc@metroenergy.co.uk',
      createdTime: DateTime(2026, 8, 11),
    ),
    MockCustomer(
      id: 'cust-4',
      title: 'City Water Works',
      country: 'Singapore',
      city: 'Singapore',
      state: 'Central',
      zip: '018989',
      address: '10 Marina Boulevard',
      address2: 'Tower 2',
      phone: '+65 6788 1200',
      email: 'scada@citywater.sg',
      createdTime: DateTime(2026, 9, 5),
    ),
  ];
});

final assetsProvider = Provider<List<MockAsset>>((ref) {
  return [
    MockAsset(
      id: 'asset-1',
      name: 'Headquarters Building A',
      type: 'Building',
      label: 'Corporate HQ - 12 Floors',
      customerName: 'Acme Smart Buildings',
      createdTime: DateTime(2026, 6, 20),
    ),
    MockAsset(
      id: 'asset-2',
      name: 'Cold Storage Warehouse #2',
      type: 'Warehouse',
      label: 'Frozen Goods Facility',
      customerName: 'Global Cold Logistics',
      createdTime: DateTime(2026, 7, 12),
    ),
    MockAsset(
      id: 'asset-3',
      name: 'Solar Substation North',
      type: 'Substation',
      label: '25MW Grid Tie',
      customerName: 'Metro Energy Grid',
      createdTime: DateTime(2026, 8, 18),
    ),
    MockAsset(
      id: 'asset-4',
      name: 'Reservoir Pumping Zone 1',
      type: 'Water Station',
      label: 'Primary Treatment Plant',
      customerName: 'City Water Works',
      createdTime: DateTime(2026, 9, 10),
    ),
  ];
});

final auditLogsProvider = Provider<List<MockAuditLog>>((ref) {
  return [
    MockAuditLog(
      id: 'log-1',
      entityName: 'Flood-Sensor-Underpass-01',
      entityType: 'Device',
      actionType: 'ATTRIBUTES_UPDATED',
      isSuccess: true,
      createdTime: DateTime(2026, 11, 17, 14, 30),
      actionData: {
        'scope': 'SHARED_SCOPE',
        'attributes': {
          'cfg_ver': 71,
          'install_height_cm': 200,
          'threshold_pct': 90,
          'type_name': 'lu_quet',
        },
      },
    ),
    MockAuditLog(
      id: 'log-2',
      entityName: 'High Temperature',
      entityType: 'Alarm',
      actionType: 'ALARM_ACK',
      isSuccess: true,
      createdTime: DateTime(2026, 11, 17, 12, 5),
      actionData: {
        'alarmId': 'alarm-2',
        'severity': 'MAJOR',
        'acknowledgedBy': 'John Doe',
      },
    ),
    MockAuditLog(
      id: 'log-3',
      entityName: 'SmartFlood-Station-02',
      entityType: 'Device',
      actionType: 'RPC_CALL',
      isSuccess: false,
      createdTime: DateTime(2026, 11, 16, 19, 32),
      actionData: {
        'method': 'getStatus',
        'params': {'verbose': true},
      },
      failureDetails:
          'TimeoutException: Device SmartFlood-Station-02 did not respond within 5000ms.',
    ),
    MockAuditLog(
      id: 'log-4',
      entityName: 'SmartFlood Monitoring',
      entityType: 'Dashboard',
      actionType: 'UPDATED',
      isSuccess: true,
      createdTime: DateTime(2026, 11, 15, 10, 20),
      actionData: {
        'dashboardId': 'dash-4',
        'title': 'SmartFlood Monitoring',
        'widgetsCount': 12,
      },
    ),
  ];
});

class NotificationsStateNotifier
    extends StateNotifier<List<MockNotificationItem>> {
  NotificationsStateNotifier()
    : super([
        MockNotificationItem(
          id: 'notif-1',
          subject: 'New Critical Alarm: High Temperature',
          text:
              'Originator: Thermostat-Floor-3 reported 31.2 °C (threshold: 30.0 °C).',
          createdTime: DateTime.now().subtract(const Duration(minutes: 14)),
          isRead: false,
          severity: AlarmSeverityType.critical,
          icon: Icons.warning_amber_rounded,
        ),
        MockNotificationItem(
          id: 'notif-2',
          subject: 'Low Battery on GPS-Tracker-Van-04',
          text: 'Battery level dropped to 14%. Please schedule charging.',
          createdTime: DateTime.now().subtract(const Duration(hours: 2)),
          isRead: false,
          severity: AlarmSeverityType.major,
          icon: Icons.battery_alert_outlined,
        ),
        MockNotificationItem(
          id: 'notif-3',
          subject: 'Device Disconnected: SmartFlood-Station-02',
          text: 'Telemetry heartbeat timeout detected on North Reservoir.',
          createdTime: DateTime.now().subtract(const Duration(hours: 18)),
          isRead: true,
          severity: AlarmSeverityType.warning,
          icon: Icons.cloud_off_outlined,
        ),
        MockNotificationItem(
          id: 'notif-4',
          subject: 'Endpoint Connected: thingsboard.democloud.xyz',
          text: 'Mobile application workspace initialized with DemoCloud PE.',
          createdTime: DateTime.now().subtract(const Duration(days: 1)),
          isRead: true,
          icon: Icons.info_outline,
        ),
      ]);

  void markAsRead(String id) {
    state = [
      for (final item in state)
        if (item.id == id) item.copyWith(isRead: true) else item,
    ];
  }

  void markAllAsRead() {
    state = [for (final item in state) item.copyWith(isRead: true)];
  }

  void deleteNotification(String id) {
    state = [
      for (final item in state)
        if (item.id != id) item,
    ];
  }

  void deleteSelected(Set<String> ids) {
    state = [
      for (final item in state)
        if (!ids.contains(item.id)) item,
    ];
  }

  void markSelectedAsRead(Set<String> ids) {
    state = [
      for (final item in state)
        if (ids.contains(item.id)) item.copyWith(isRead: true) else item,
    ];
  }
}

final notificationsProvider =
    StateNotifierProvider<
      NotificationsStateNotifier,
      List<MockNotificationItem>
    >((ref) {
      return NotificationsStateNotifier();
    });

class UserProfileNotifier extends StateNotifier<MockUserProfile> {
  UserProfileNotifier() : super(const MockUserProfile());

  void updateProfile(MockUserProfile updated) {
    state = updated;
  }
}

final userProfileProvider =
    StateNotifierProvider<UserProfileNotifier, MockUserProfile>((ref) {
      return UserProfileNotifier();
    });

/// Seeded entity relations for Demo Mode (Asset <-> Device hierarchy).
final List<TbEntityRelationInfo> demoEntityRelations = [
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-1'),
    to: EntityId(entityType: EntityType.device, id: 'dev-1'),
    type: 'Contains',
    fromName: 'Headquarters Building A',
    toName: 'Thermostat-Floor-1',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-1'),
    to: EntityId(entityType: EntityType.device, id: 'dev-2'),
    type: 'Contains',
    fromName: 'Headquarters Building A',
    toName: 'Thermostat-Floor-3',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-2'),
    to: EntityId(entityType: EntityType.device, id: 'dev-3'),
    type: 'Contains',
    fromName: 'Cold Storage Warehouse #2',
    toName: 'Thermostat-Warehouse',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-2'),
    to: EntityId(entityType: EntityType.device, id: 'dev-5'),
    type: 'Contains',
    fromName: 'Cold Storage Warehouse #2',
    toName: 'GPS-Tracker-Van-04',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-3'),
    to: EntityId(entityType: EntityType.device, id: 'dev-4'),
    type: 'Contains',
    fromName: 'Solar Substation North',
    toName: 'EM-Main-Feeder-01',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-4'),
    to: EntityId(entityType: EntityType.device, id: 'dev-6'),
    type: 'Contains',
    fromName: 'Reservoir Pumping Zone 1',
    toName: 'SmartFlood-Station-02',
  ),
  const TbEntityRelationInfo(
    from: EntityId(entityType: EntityType.asset, id: 'asset-4'),
    to: EntityId(entityType: EntityType.device, id: 'dev-7'),
    type: 'Contains',
    fromName: 'Reservoir Pumping Zone 1',
    toName: 'Flood-Sensor-Underpass-01',
  ),
];

const List<TbAttributeEntry> _smartFloodSharedAttributes = [
  TbAttributeEntry(
    key: 'cfg_ver',
    value: 71,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'install_height_cm',
    value: 200,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'interval_emergency_s',
    value: 60,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_measure_interval_s',
    value: 120,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'interval_normal_s',
    value: 180,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'log_interval_watch_s',
    value: 60,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'log_interval_s',
    value: 90,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'upload_interval_s',
    value: 900,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'reboot_req_id',
    value: 8,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'sample_count',
    value: 5,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'threshold_pct',
    value: 90,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'threshold_rate',
    value: 2,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'type_name',
    value: 'lu_quet',
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_calm_count',
    value: 1,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_enter_pct_of_threshold',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_exit_pct_of_threshold',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_rise_enter_pct',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'watch_rise_stay_pct',
    value: 5,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'net_backoff_1_s',
    value: 900,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'net_backoff_2_s',
    value: 3600,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
  TbAttributeEntry(
    key: 'net_backoff_max_s',
    value: 10800,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.sharedScope,
  ),
];

const List<TbAttributeEntry> _smartFloodClientAttributes = [
  TbAttributeEntry(
    key: 'active_cfg_ver',
    value: 71,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_install_height_cm',
    value: 200,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_interval_emergency_s',
    value: 60,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_measure_interval_s',
    value: 120,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_interval_normal_s',
    value: 180,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_log_interval_watch_s',
    value: 60,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_log_interval_s',
    value: 90,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_upload_interval_s',
    value: 900,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_sample_count',
    value: 5,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_threshold_pct',
    value: 90,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_threshold_rate',
    value: 2,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_type',
    value: 'lu_quet',
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_calm_count',
    value: 1,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_enter_pct_of_threshold',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_exit_pct_of_threshold',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_rise_enter_pct',
    value: 100,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_watch_rise_stay_pct',
    value: 5,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_net_backoff_1_s',
    value: 900,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_net_backoff_2_s',
    value: 3600,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
  TbAttributeEntry(
    key: 'active_net_backoff_max_s',
    value: 10800,
    lastUpdateTs: 1731840000000,
    scope: TbAttributeScope.clientScope,
  ),
];

/// Seeded device attributes per scope for Demo Mode (including sensor map coordinates).
final Map<String, Map<TbAttributeScope, List<TbAttributeEntry>>>
demoDeviceAttributes = {
  'dev-1': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'inactivityAlarmTime',
        value: 1731840000000,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'floor',
        value: '1',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'latitude',
        value: 21.0285,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.8048,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Kim Ma - Lieu Giai',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    TbAttributeScope.sharedScope: const [
      TbAttributeEntry(
        key: 'targetTemp',
        value: 22.0,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.sharedScope,
      ),
      TbAttributeEntry(
        key: 'fanMode',
        value: 'AUTO',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.sharedScope,
      ),
    ],
    TbAttributeScope.clientScope: const [
      TbAttributeEntry(
        key: 'firmwareVersion',
        value: '1.8',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.clientScope,
      ),
    ],
  },
  'dev-2': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'inactivityTimeout',
        value: 600,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'latitude',
        value: 21.0124,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.8012,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Lang Ha - Thai Ha',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    TbAttributeScope.sharedScope: const [
      TbAttributeEntry(
        key: 'targetTemp',
        value: 21.0,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.sharedScope,
      ),
    ],
    TbAttributeScope.clientScope: const [
      TbAttributeEntry(
        key: 'firmwareVersion',
        value: '1.9',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.clientScope,
      ),
    ],
  },
  'dev-3': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'region',
        value: 'TP. Hồ Chí Minh',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
  },
  'dev-4': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'latitude',
        value: 21.0352,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.7938,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Cau Giay - Xuan Thuy',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
  },
  'dev-6': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'latitude',
        value: 20.9968,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.8041,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Nguyen Trai - Khuat Duy Tien',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    TbAttributeScope.sharedScope: _smartFloodSharedAttributes,
    TbAttributeScope.clientScope: _smartFloodClientAttributes,
  },
  'dev-7': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'latitude',
        value: 21.0069,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.7924,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Tran Duy Hung - Pham Hung',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    TbAttributeScope.sharedScope: _smartFloodSharedAttributes,
    TbAttributeScope.clientScope: _smartFloodClientAttributes,
  },
  'dev-8': {
    TbAttributeScope.serverScope: const [
      TbAttributeEntry(
        key: 'latitude',
        value: 21.0245,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'longitude',
        value: 105.8412,
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
      TbAttributeEntry(
        key: 'address',
        value: 'Chuong Duong - Song Hong',
        lastUpdateTs: 1731840000000,
        scope: TbAttributeScope.serverScope,
      ),
    ],
    TbAttributeScope.sharedScope: _smartFloodSharedAttributes,
    TbAttributeScope.clientScope: _smartFloodClientAttributes,
  },
};

/// Seeded persistent RPCs for Demo Mode.
final Map<String, List<TbPersistentRpc>> demoPersistentRpcs = {
  'dev-2': [
    TbPersistentRpc(
      id: 'rpc-1',
      deviceId: 'dev-2',
      createdTime: DateTime(2026, 11, 17, 14, 25).millisecondsSinceEpoch,
      status: RpcStatus.successful,
      request: const {
        'method': 'setTargetTemp',
        'params': {'value': 21.0},
      },
      response: const {'applied': true},
    ),
  ],
  'dev-6': [
    TbPersistentRpc(
      id: 'rpc-2',
      deviceId: 'dev-6',
      createdTime: DateTime(2026, 11, 16, 19, 32).millisecondsSinceEpoch,
      status: RpcStatus.timeout,
      request: const {
        'method': 'getStatus',
        'params': {'verbose': true},
      },
    ),
  ],
};

/// Seeded OTA packages (`FIRMWARE` & `SOFTWARE`) for Demo Mode.
final List<TbOtaPackageInfo> demoOtaPackages = [
  TbOtaPackageInfo(
    id: 'ota-fw-1',
    type: OtaPackageType.firmware,
    title: 'Zephyr HVAC',
    version: '1.9',
    tag: 'Zephyr HVAC 1.9',
    deviceProfileId: 'dp-1',
    createdTime: DateTime(2026, 11, 18, 9, 30).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'zephyr.signed.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        'c6ae3435e3c8a8bc8629037254f51b3ee2ff8a2317abbfdc043c54ba20579ef6',
    dataSize: 106736,
    additionalInfo: const {
      'description': 'PID loop tuning and MQTT TLS reconnect fix.',
    },
  ),
  TbOtaPackageInfo(
    id: 'ota-fw-2',
    type: OtaPackageType.firmware,
    title: 'Zephyr HVAC',
    version: '1.8',
    tag: 'Zephyr HVAC 1.8',
    deviceProfileId: 'dp-1',
    createdTime: DateTime(2026, 11, 10, 14, 15).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'zephyr.signed.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        '8a41b9e2d105c72e49f036a1cc418e7b1102a59d72ce01ab84f5129dd3e4c019',
    dataSize: 104192,
    additionalInfo: const {'description': 'Baseline production HVAC build.'},
  ),
  TbOtaPackageInfo(
    id: 'ota-fw-3',
    type: OtaPackageType.firmware,
    title: 'Modbus Grid',
    version: '2.1',
    tag: 'Modbus Grid 2.1',
    deviceProfileId: 'dp-2',
    createdTime: DateTime(2026, 11, 15, 11, 0).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'em-modbus-2.1.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        '3f92d170b5c4481e90dd612f7e81ba0c54d21873a9b0e4c11284f07d5c62a840',
    dataSize: 198656,
  ),
  TbOtaPackageInfo(
    id: 'ota-fw-4',
    type: OtaPackageType.firmware,
    title: 'GNSS Fleet',
    version: '3.0',
    tag: 'GNSS Fleet 3.0',
    deviceProfileId: 'dp-3',
    createdTime: DateTime(2026, 11, 12, 16, 40).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'gnss-tracker-3.0.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        '7d14c082a91b33e45f6019d8b2e74a1c0893f4612cb0e7d5a34918b7e62c5f11',
    dataSize: 152400,
  ),
  TbOtaPackageInfo(
    id: 'ota-fw-5',
    type: OtaPackageType.firmware,
    title: 'Test',
    version: '1.9',
    tag: 'Test 1.9',
    deviceProfileId: 'dp-4',
    createdTime: DateTime(2026, 11, 18, 8, 20).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'smartflood-1.9.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        '1b68e4209c71d53f82a04b69e1c73d84f2905a16c3e8b740d912f56a3c84e702',
    dataSize: 88320,
    additionalInfo: const {
      'description': 'SmartFlood firmware v1.9 (WATCH & EMERGENCY mode).',
    },
  ),
  TbOtaPackageInfo(
    id: 'ota-fw-6',
    type: OtaPackageType.firmware,
    title: 'Test',
    version: '1.8',
    tag: 'Test 1.8',
    deviceProfileId: 'dp-4',
    createdTime: DateTime(2026, 11, 2, 10, 0).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'smartflood-1.8.bin',
    contentType: 'application/octet-stream',
    checksumAlgorithm: 'SHA256',
    checksum:
        '4a71c9208d31e52f19b04a68c1d73e84f2905b16c3e8a740d912f56a3c84e811',
    dataSize: 86528,
    additionalInfo: const {'description': 'SmartFlood baseline v1.8.'},
  ),
  TbOtaPackageInfo(
    id: 'ota-sw-1',
    type: OtaPackageType.software,
    title: 'Edge Telemetry Agent',
    version: '1.2.0',
    tag: 'Edge Telemetry Agent 1.2.0',
    deviceProfileId: 'dp-1',
    createdTime: DateTime(2026, 11, 16, 17, 5).millisecondsSinceEpoch,
    hasData: true,
    fileName: 'edge-agent-1.2.0.tar.gz',
    contentType: 'application/gzip',
    checksumAlgorithm: 'SHA256',
    checksum:
        '5e09a314f782b6c0d419e83a7b52c9104f68d23e1a97b45c8036f12d9e48a633',
    dataSize: 412672,
  ),
];

/// Seeded assignee candidates for Demo Mode alarms.
const List<TbUserEmailInfo> demoAssignees = [
  TbUserEmailInfo(
    id: 'user-1',
    email: 'tenant@thingsboard.org',
    firstName: 'John',
    lastName: 'Doe',
  ),
  TbUserEmailInfo(
    id: 'user-2',
    email: 'alice.ops@thingsboard.org',
    firstName: 'Alice',
    lastName: 'Morgan',
  ),
  TbUserEmailInfo(
    id: 'user-3',
    email: 'bob.noc@thingsboard.org',
    firstName: 'Bob',
    lastName: 'Chen',
  ),
];

/// Generates deterministic 24-hour telemetry history points for Demo Mode charts.
Map<String, List<TbTsPoint>> buildDemoTelemetryHistory({
  required List<String> keys,
  required int startTs,
  required int endTs,
  int count = 24,
}) {
  final safeCount = count < 2 ? 2 : count;
  final step = (endTs - startTs) ~/ (safeCount - 1);
  final result = <String, List<TbTsPoint>>{};

  for (final key in keys) {
    final norm = key.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
    if (norm == 'waterlevelpct') {
      result[key] = [
        for (var i = 0; i < safeCount; i++)
          () {
            final v = double.parse(
              (18.0 + (22.0 * (i / (safeCount - 1)))).toStringAsFixed(0),
            );
            return TbTsPoint(
              ts: startTs + step * i,
              rawValue: v,
              numericValue: v,
            );
          }(),
      ];
      continue;
    }

    if (norm == 'waterdistancecm') {
      result[key] = [
        for (var i = 0; i < safeCount; i++)
          () {
            final v = double.parse(
              (164.0 - (44.0 * (i / (safeCount - 1)))).toStringAsFixed(0),
            );
            return TbTsPoint(
              ts: startTs + step * i,
              rawValue: v,
              numericValue: v,
            );
          }(),
      ];
      continue;
    }

    if (norm.contains('waterlevel') || norm == 'level') {
      result[key] = [
        for (var i = 0; i < safeCount; i++)
          () {
            final v = double.parse(
              (36.0 + (44.0 * (i / (safeCount - 1)))).toStringAsFixed(1),
            );
            return TbTsPoint(
              ts: startTs + step * i,
              rawValue: v,
              numericValue: v,
            );
          }(),
      ];
      continue;
    }

    if (norm == 'batterymv') {
      result[key] = [
        for (var i = 0; i < safeCount; i++)
          () {
            final v = (3310 - (21 * i ~/ (safeCount - 1))).toDouble();
            return TbTsPoint(
              ts: startTs + step * i,
              rawValue: v,
              numericValue: v,
            );
          }(),
      ];
      continue;
    }

    if (norm.contains('batt') || norm == 'soc' || norm == 'vbat') {
      result[key] = [
        for (var i = 0; i < safeCount; i++)
          () {
            final v = double.parse(
              (100.0 - (4.0 * (i / (safeCount - 1)))).toStringAsFixed(0),
            );
            return TbTsPoint(
              ts: startTs + step * i,
              rawValue: v,
              numericValue: v,
            );
          }(),
      ];
      continue;
    }

    final base = switch (norm) {
      'temperature' || 'temperaturec' => 27.6,
      'humidity' => 48.0,
      'voltage' => 230.0,
      'power' || 'activepower' || 'powerconsumption' => 3.8,
      'speed' || 'avgspeed' => 55.0,
      'flowrate' => 1.2,
      'rainfall' => 36.0,
      'pressure' || 'pipepressure' => 4.1,
      _ => 20.0,
    };
    final amplitude = switch (norm) {
      'temperature' || 'temperaturec' => 2.2,
      'humidity' => 6.0,
      'voltage' => 2.5,
      'power' || 'activepower' || 'powerconsumption' => 0.9,
      'flowrate' => 0.3,
      'rainfall' => 8.0,
      _ => 4.0,
    };

    result[key] = [
      for (var i = 0; i < safeCount; i++)
        TbTsPoint(
          ts: startTs + step * i,
          rawValue: double.parse(
            (base + amplitude * (((i % 6) - 2.5) / 2.5)).toStringAsFixed(2),
          ),
          numericValue: double.parse(
            (base + amplitude * (((i % 6) - 2.5) / 2.5)).toStringAsFixed(2),
          ),
        ),
    ];
  }
  return result;
}

/// Seeded user notification preferences for Demo Mode.
const TbUserNotificationSettings demoNotificationSettings =
    TbUserNotificationSettings(
      prefs: {
        'ALARM': {'WEB': true, 'MOBILE_APP': true, 'EMAIL': true},
        'DEVICE_ACTIVITY': {'WEB': true, 'MOBILE_APP': true, 'EMAIL': false},
      },
    );

/// Seeded general user settings for Demo Mode.
const Map<String, dynamic> demoUserGeneralSettings = {
  'lang': 'vi_VN',
  'unitSystem': 'METRIC',
  'homeDashboardHideToolbar': true,
};

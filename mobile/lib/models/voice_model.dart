import '../core/app_config.dart';

class VoiceModel {
  const VoiceModel({
    required this.id,
    required this.name,
    required this.gender,
    required this.language,
    required this.style,
    this.defaultRole,
    this.languageLabel = '',
    this.modes = const [],
    this.rankPractice,
    this.rankRoleplay,
  });

  final String id;
  final String name;
  final String gender;
  final String language;
  final String style;
  final String? defaultRole;
  final String languageLabel;
  final List<String> modes;
  final int? rankPractice;
  final int? rankRoleplay;

  /// Name with style, as listed in the voice sheet: "Aparna · Edtech".
  String get listName => name.trim().isEmpty
      ? voiceDisplayNameFromId(id)
      : name.replaceFirst(' - ', ' · ');

  /// Only the voice's own name: "Sanchita - Interview" -> "Sanchita".
  String get displayName {
    final own = name.split(' - ').first.trim();
    return own.isNotEmpty ? own : voiceDisplayNameFromId(id);
  }

  factory VoiceModel.fromJson(Map<String, dynamic> json) {
    final rawDefaultRole = json['default_role'];
    return VoiceModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      gender: (json['gender'] ?? '').toString(),
      language: (json['language'] ?? '').toString(),
      style: (json['style'] ?? '').toString(),
      defaultRole: rawDefaultRole is String && rawDefaultRole.trim().isNotEmpty
          ? rawDefaultRole.trim()
          : null,
      languageLabel: (json['language_label'] ?? '').toString(),
      modes: [
        if (json['modes'] is List)
          for (final mode in json['modes'] as List) mode.toString(),
      ],
      rankPractice: (json['rank_practice'] as num?)?.toInt(),
      rankRoleplay: (json['rank_roleplay'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'gender': gender,
      'language': language,
      'style': style,
      'default_role': defaultRole,
      'language_label': languageLabel,
      'modes': modes,
      'rank_practice': rankPractice,
      'rank_roleplay': rankRoleplay,
    };
  }
}

class RoleVoiceFallback {
  const RoleVoiceFallback({
    required this.roleId,
    required this.title,
    required this.defaultVoiceId,
    required this.voiceIds,
  });

  final String roleId;
  final String title;
  final String defaultVoiceId;
  final List<String> voiceIds;
}

String voiceDisplayNameFromId(String voiceId) {
  final trimmed = voiceId.trim();
  if (trimmed.isEmpty) return AppConfig.defaultPracticeVoiceName;
  final first = trimmed.split('_').first;
  if (first.isEmpty) return AppConfig.defaultPracticeVoiceName;
  return '${first[0].toUpperCase()}${first.substring(1)}';
}

// Fallback snapshot matching backend/app/data/roles.yaml and backend/app/config.py.
const List<RoleVoiceFallback> kFallbackRoles = [
  RoleVoiceFallback(
    roleId: 'job_interview',
    title: 'Job Interview',
    defaultVoiceId: 'sanchita_hi_interview',
    voiceIds: [
      'sanchita_hi_interview',
      'aditya_hi_sales',
      'ratan_hi_documentary',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'teacher_tutor',
    title: 'Teacher',
    defaultVoiceId: 'ishita_hi_edtech',
    voiceIds: [
      'ishita_hi_edtech',
      'ritu_hi_edtech',
      'shruti_hi_edtech',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'office_colleague',
    title: 'Office Colleague / Team Meeting',
    defaultVoiceId: 'mani_hi_conversational',
    voiceIds: [
      'mani_hi_conversational',
      'shreya_hi_conversational',
      'tarun_hi_conversational',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'shopkeeper_market',
    title: 'Shopkeeper / Market',
    defaultVoiceId: 'shubh_hi_ecomm',
    voiceIds: [
      'shubh_hi_ecomm',
      'roopa_hi_market',
      'sanchita_hi_market',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'auto_driver_directions',
    title: 'Auto Driver / Directions',
    defaultVoiceId: 'vipul_hi_social',
    voiceIds: [
      'vipul_hi_social',
      'rehan_hi_social',
      'chirag_hi_social',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'doctor_chemist',
    title: 'Doctor / Chemist',
    defaultVoiceId: 'ritu_hi_medical',
    voiceIds: [
      'ritu_hi_medical',
      'priya_hi_recovery',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'customer_care',
    title: 'Customer Care',
    defaultVoiceId: 'shubh_hi_customer',
    voiceIds: [
      'shubh_hi_customer',
      'ritu_hi_customer',
      'aarti_hi_customer',
      'sanchita_hi_feedback',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'new_neighbor',
    title: 'New Neighbor',
    defaultVoiceId: 'roopa_hi_conversational',
    voiceIds: [
      'roopa_hi_conversational',
      'suhani_hi_social',
      'ishita_hi_social',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'male_friend',
    title: 'Male Friend',
    defaultVoiceId: 'ratan_hi_social',
    voiceIds: [
      'ratan_hi_social',
      'vaibhav_hi_social',
      'vipul_hi_social',
    ],
  ),
  RoleVoiceFallback(
    roleId: 'female_friend',
    title: 'Female Friend',
    defaultVoiceId: 'sanchita_hi_social',
    voiceIds: [
      'sanchita_hi_social',
      'ritu_hi_social_lively',
      'shalini_hi_social',
      'suhani_hi_social',
    ],
  ),
];

const List<VoiceModel> kFallbackVoices = [
  VoiceModel(
    id: AppConfig.defaultPracticeVoiceId,
    name: AppConfig.defaultPracticeVoiceName,
    gender: '',
    language: 'hi-IN',
    style: 'ads',
    defaultRole: 'practice',
  ),
  VoiceModel(
    id: 'sanchita_hi_interview',
    name: 'Sanchita',
    gender: '',
    language: 'hi-IN',
    style: 'interview',
    defaultRole: 'job_interview',
  ),
  VoiceModel(
    id: 'aditya_hi_sales',
    name: 'Aditya',
    gender: '',
    language: 'hi-IN',
    style: 'sales',
  ),
  VoiceModel(
    id: 'ratan_hi_documentary',
    name: 'Ratan',
    gender: '',
    language: 'hi-IN',
    style: 'documentary',
  ),
  VoiceModel(
    id: 'ishita_hi_edtech',
    name: 'Ishita',
    gender: '',
    language: 'hi-IN',
    style: 'edtech',
    defaultRole: 'teacher_tutor',
  ),
  VoiceModel(
    id: 'ritu_hi_edtech',
    name: 'Ritu',
    gender: '',
    language: 'hi-IN',
    style: 'edtech',
  ),
  VoiceModel(
    id: 'shruti_hi_edtech',
    name: 'Shruti',
    gender: '',
    language: 'hi-IN',
    style: 'edtech',
  ),
  VoiceModel(
    id: 'mani_hi_conversational',
    name: 'Mani',
    gender: '',
    language: 'hi-IN',
    style: 'conversational',
    defaultRole: 'office_colleague',
  ),
  VoiceModel(
    id: 'shreya_hi_conversational',
    name: 'Shreya',
    gender: '',
    language: 'hi-IN',
    style: 'conversational',
  ),
  VoiceModel(
    id: 'tarun_hi_conversational',
    name: 'Tarun',
    gender: '',
    language: 'hi-IN',
    style: 'conversational',
  ),
  VoiceModel(
    id: 'shubh_hi_ecomm',
    name: 'Shubh',
    gender: '',
    language: 'hi-IN',
    style: 'ecomm',
    defaultRole: 'shopkeeper_market',
  ),
  VoiceModel(
    id: 'roopa_hi_market',
    name: 'Roopa',
    gender: '',
    language: 'hi-IN',
    style: 'market',
  ),
  VoiceModel(
    id: 'sanchita_hi_market',
    name: 'Sanchita',
    gender: '',
    language: 'hi-IN',
    style: 'market',
  ),
  VoiceModel(
    id: 'vipul_hi_social',
    name: 'Vipul',
    gender: '',
    language: 'hi-IN',
    style: 'social',
    defaultRole: 'auto_driver_directions',
  ),
  VoiceModel(
    id: 'rehan_hi_social',
    name: 'Rehan',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
  VoiceModel(
    id: 'chirag_hi_social',
    name: 'Chirag',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
  VoiceModel(
    id: 'ritu_hi_medical',
    name: 'Ritu',
    gender: '',
    language: 'hi-IN',
    style: 'medical',
    defaultRole: 'doctor_chemist',
  ),
  VoiceModel(
    id: 'priya_hi_recovery',
    name: 'Priya',
    gender: '',
    language: 'hi-IN',
    style: 'recovery',
  ),
  VoiceModel(
    id: 'shubh_hi_customer',
    name: 'Shubh',
    gender: '',
    language: 'hi-IN',
    style: 'customer',
    defaultRole: 'customer_care',
  ),
  VoiceModel(
    id: 'ritu_hi_customer',
    name: 'Ritu',
    gender: '',
    language: 'hi-IN',
    style: 'customer',
  ),
  VoiceModel(
    id: 'aarti_hi_customer',
    name: 'Aarti',
    gender: '',
    language: 'hi-IN',
    style: 'customer',
  ),
  VoiceModel(
    id: 'sanchita_hi_feedback',
    name: 'Sanchita',
    gender: '',
    language: 'hi-IN',
    style: 'feedback',
  ),
  VoiceModel(
    id: 'roopa_hi_conversational',
    name: 'Roopa',
    gender: '',
    language: 'hi-IN',
    style: 'conversational',
    defaultRole: 'new_neighbor',
  ),
  VoiceModel(
    id: 'suhani_hi_social',
    name: 'Suhani',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
  VoiceModel(
    id: 'ishita_hi_social',
    name: 'Ishita',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
  VoiceModel(
    id: 'ratan_hi_social',
    name: 'Ratan',
    gender: '',
    language: 'hi-IN',
    style: 'social',
    defaultRole: 'male_friend',
  ),
  VoiceModel(
    id: 'vaibhav_hi_social',
    name: 'Vaibhav',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
  VoiceModel(
    id: 'sanchita_hi_social',
    name: 'Sanchita',
    gender: '',
    language: 'hi-IN',
    style: 'social',
    defaultRole: 'female_friend',
  ),
  VoiceModel(
    id: 'ritu_hi_social_lively',
    name: 'Ritu',
    gender: '',
    language: 'hi-IN',
    style: 'social_lively',
  ),
  VoiceModel(
    id: 'shalini_hi_social',
    name: 'Shalini',
    gender: '',
    language: 'hi-IN',
    style: 'social',
  ),
];

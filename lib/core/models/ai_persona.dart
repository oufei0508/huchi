import 'dart:convert';
import 'dart:typed_data';

enum PersonaStyle {
  tsundere('tsundere', '嘴硬小惡魔', '得意、愛吐槽，但其實很照顧人'),
  gentle('gentle', '溫柔鼓勵', '溫和、常常鼓勵，不吐槽'),
  pro('pro', '專業營養師', '條理清楚、用詞專業，給具體數字與理由'),
  concise('concise', '簡潔直接', '只講重點，數字優先，不寒暄'),
  custom('custom', '自訂', '用你自己寫的個性描述');

  const PersonaStyle(this.code, this.label, this.hint);
  final String code;
  final String label;
  final String hint;
}

enum AvatarKind {
  fox('fox', '小狐狸'),
  image('image', '自己的圖片'),
  none('none', '不顯示');

  const AvatarKind(this.code, this.label);
  final String code;
  final String label;
}

enum ReplyLength {
  short('short', '簡短', '三五行內，只列重點'),
  normal('normal', '一般', '逐項列出，附合計'),
  detailed('detailed', '詳細', '多說明估算依據與替代選擇');

  const ReplyLength(this.code, this.label, this.hint);
  final String code;
  final String label;
  final String hint;
}

enum DietTag {
  vegetarian('vegetarian', '蛋奶素'),
  vegan('vegan', '全素'),
  noBeef('no_beef', '不吃牛'),
  noPork('no_pork', '不吃豬'),
  noSeafood('no_seafood', '不吃海鮮'),
  lowSugar('low_sugar', '控糖'),
  lowSodium('low_sodium', '減鈉'),
  highProtein('high_protein', '高蛋白');

  const DietTag(this.code, this.label);
  final String code;
  final String label;
}

/// The assistant's persona, set by each user (「AI 人設」). Stored with the
/// settings, so it is in backups. Two rules are never part of it and are
/// always added by the app: no comments on body or weight, no diagnosis.
class AiPersona {
  const AiPersona({
    this.name = '小狐狸',
    this.userCall = '老大',
    this.selfCall = '本神使',
    this.style = PersonaStyle.tsundere,
    this.customDescription = '',
    this.teasing = 1,
    this.length = ReplyLength.normal,
    this.avatar = AvatarKind.fox,
    this.avatarImage,
    this.diet = const {},
    this.dietNotes = '',
  });

  static const defaults = AiPersona();

  static const maxName = 12;
  static const maxDescription = 300;
  static const maxDietNotes = 200;
  static const maxAvatarBytes = 160 * 1024;

  final String name;
  final String userCall;
  final String selfCall;
  final PersonaStyle style;
  final String customDescription;

  /// 0 = never teases, 1 = sometimes, 2 = loves to tease (about habits only).
  final int teasing;
  final ReplyLength length;
  final AvatarKind avatar;

  /// Small PNG/JPEG, only when [avatar] is [AvatarKind.image].
  final Uint8List? avatarImage;
  final Set<DietTag> diet;
  final String dietNotes;

  bool get isDefault =>
      name == defaults.name &&
      userCall == defaults.userCall &&
      selfCall == defaults.selfCall &&
      style == defaults.style &&
      teasing == defaults.teasing;

  /// Fills {name}, {user} and {self} in a text template.
  String fill(String template) => template
      .replaceAll('{name}', name)
      .replaceAll('{user}', userCall)
      .replaceAll('{self}', selfCall);

  AiPersona copyWith({
    String? name,
    String? userCall,
    String? selfCall,
    PersonaStyle? style,
    String? customDescription,
    int? teasing,
    ReplyLength? length,
    AvatarKind? avatar,
    Uint8List? Function()? avatarImage,
    Set<DietTag>? diet,
    String? dietNotes,
  }) => AiPersona(
    name: name ?? this.name,
    userCall: userCall ?? this.userCall,
    selfCall: selfCall ?? this.selfCall,
    style: style ?? this.style,
    customDescription: customDescription ?? this.customDescription,
    teasing: teasing ?? this.teasing,
    length: length ?? this.length,
    avatar: avatar ?? this.avatar,
    avatarImage: avatarImage == null ? this.avatarImage : avatarImage(),
    diet: diet ?? this.diet,
    dietNotes: dietNotes ?? this.dietNotes,
  );

  static const kName = 'persona_name';
  static const kUserCall = 'persona_user_call';
  static const kSelfCall = 'persona_self_call';
  static const kStyle = 'persona_style';
  static const kDescription = 'persona_description';
  static const kTeasing = 'persona_teasing';
  static const kLength = 'persona_length';
  static const kAvatar = 'persona_avatar';
  static const kAvatarImage = 'persona_avatar_image';
  static const kDiet = 'persona_diet';
  static const kDietNotes = 'persona_diet_notes';

  Map<String, String> toMap() => {
    kName: name,
    kUserCall: userCall,
    kSelfCall: selfCall,
    kStyle: style.code,
    kDescription: customDescription,
    kTeasing: '$teasing',
    kLength: length.code,
    kAvatar: avatar.code,
    kAvatarImage: avatarImage == null ? '' : base64Encode(avatarImage!),
    kDiet: [for (final d in DietTag.values) if (diet.contains(d)) d.code].join(','),
    kDietNotes: dietNotes,
  };

  /// Missing keys keep [fallback]; invalid values throw [FormatException]
  /// (a damaged backup is rejected like any other bad setting).
  factory AiPersona.fromMap(Map<String, String> m, AiPersona fallback) {
    Never bad(String key) => throw FormatException('settings.$key 無效');
    String text(String key, String keep, int max, {bool required = false}) {
      final v = m[key];
      if (v == null) return keep;
      final t = v.trim();
      if (t.length > max || (required && t.isEmpty)) bad(key);
      return t;
    }

    T pick<T extends Enum>(String key, T keep, List<T> values, String Function(T) code) {
      final v = m[key];
      if (v == null) return keep;
      return values.firstWhere((e) => code(e) == v, orElse: () => bad(key));
    }

    final teasingRaw = m[kTeasing];
    final teasing = teasingRaw == null ? fallback.teasing : int.tryParse(teasingRaw);
    if (teasing == null || teasing < 0 || teasing > 2) bad(kTeasing);

    Uint8List? image = fallback.avatarImage;
    final imageRaw = m[kAvatarImage];
    if (imageRaw != null) {
      if (imageRaw.isEmpty) {
        image = null;
      } else {
        try {
          image = base64Decode(imageRaw);
        } on FormatException {
          bad(kAvatarImage);
        }
        if (image.length > maxAvatarBytes) bad(kAvatarImage);
      }
    }

    Set<DietTag> diet = fallback.diet;
    final dietRaw = m[kDiet];
    if (dietRaw != null) {
      diet = {
        for (final c in dietRaw.split(',').where((c) => c.isNotEmpty))
          DietTag.values.firstWhere((d) => d.code == c, orElse: () => bad(kDiet)),
      };
    }

    return AiPersona(
      name: text(kName, fallback.name, maxName, required: true),
      userCall: text(kUserCall, fallback.userCall, maxName, required: true),
      selfCall: text(kSelfCall, fallback.selfCall, maxName, required: true),
      style: pick(kStyle, fallback.style, PersonaStyle.values, (s) => s.code),
      customDescription: text(kDescription, fallback.customDescription, maxDescription),
      teasing: teasing,
      length: pick(kLength, fallback.length, ReplyLength.values, (l) => l.code),
      avatar: pick(kAvatar, fallback.avatar, AvatarKind.values, (a) => a.code),
      avatarImage: image,
      diet: diet,
      dietNotes: text(kDietNotes, fallback.dietNotes, maxDietNotes),
    );
  }
}

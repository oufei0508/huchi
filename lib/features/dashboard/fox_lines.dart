import '../../core/models/ai_persona.dart';
import '../../widgets/fox_mascot.dart';

enum _When { lateNight, overGoal, morningEmpty, empty, few, many }

/// Lines per style, with {user} / {self} filled from the persona.
const _lines = <PersonaStyle, Map<_When, String>>{
  PersonaStyle.tsundere: {
    _When.lateNight: '都這麼晚了還不睡？……記完就快去休息啦，笨蛋。',
    _When.overGoal: '今天吃得比目標多一點，沒關係的。明天照計畫來就好，{self}陪你。',
    _When.morningEmpty: '{user}早安～早餐吃了沒？吃了要跟{self}報告喔。',
    _When.empty: '欸～今天一筆都還沒記？真拿你沒辦法呢，快去記一下～',
    _When.few: '有在記嘛，哼哼，{self}就勉強誇你一下～',
    _When.many: '今天記得很勤快嘛……才、才不是在誇你喔！',
  },
  PersonaStyle.gentle: {
    _When.lateNight: '{user}，夜深了，記完就早點休息吧。',
    _When.overGoal: '今天比目標多一點也沒關係，明天再慢慢調整就好。',
    _When.morningEmpty: '{user}早安！今天也一起好好吃飯吧。',
    _When.empty: '今天還沒有紀錄喔，吃了什麼隨時記下來就好。',
    _When.few: '有在記錄了，做得很好！',
    _When.many: '今天記得好完整，真的很棒。',
  },
  PersonaStyle.pro: {
    _When.lateNight: '時間晚了，建議記完今日紀錄後休息，睡眠也會影響食慾。',
    _When.overGoal: '今日熱量已超過目標，明天依計畫回到原本的攝取即可，不需刻意補償。',
    _When.morningEmpty: '早安。規律的早餐有助於全天的熱量控制。',
    _When.empty: '今日尚無紀錄。及時記錄能讓估算更準確。',
    _When.few: '已開始記錄，請持續補上其餘餐次。',
    _When.many: '今日紀錄完整，數據可信度高。',
  },
  PersonaStyle.concise: {
    _When.lateNight: '很晚了，記完就睡。',
    _When.overGoal: '今天超過目標，明天照計畫。',
    _When.morningEmpty: '早安，記得記早餐。',
    _When.empty: '今天還沒記錄。',
    _When.few: '記錄中。',
    _When.many: '今天記得很完整。',
  },
};

/// What the assistant says on the home page.
///
/// Teasing is only ever about using the app (forgetting to log, staying up
/// late). Calories over the goal, weight and body fat are the user's
/// wellbeing: there it is always gentle and never comments on the body.
/// Deterministic, so the same situation always gives the same line.
({String text, FoxMood mood}) foxLine({
  AiPersona persona = AiPersona.defaults,
  required int hour,
  required int entriesToday,
  required double calories,
  required double calorieGoal,
}) {
  final _When when;
  if (hour >= 23 || hour < 4) {
    when = _When.lateNight;
  } else if (calorieGoal > 0 && calories > calorieGoal) {
    when = _When.overGoal;
  } else if (entriesToday == 0) {
    when = hour < 11 ? _When.morningEmpty : _When.empty;
  } else {
    when = entriesToday < 3 ? _When.few : _When.many;
  }
  // A custom personality has no fixed lines; use the gentle ones. A
  // tsundere persona set to "never tease" also gets the gentle ones.
  var style = persona.style == PersonaStyle.custom ? PersonaStyle.gentle : persona.style;
  if (style == PersonaStyle.tsundere && persona.teasing == 0) style = PersonaStyle.gentle;
  final mood = switch (when) {
    _When.lateNight || _When.overGoal => FoxMood.gentle,
    _When.morningEmpty || _When.many => FoxMood.happy,
    _When.empty || _When.few => style == PersonaStyle.tsundere ? FoxMood.smug : FoxMood.gentle,
  };
  return (text: persona.fill(_lines[style]![when]!), mood: mood);
}

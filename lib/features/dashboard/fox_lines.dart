import '../../widgets/fox_mascot.dart';

/// What 小狐狸 says on the home page.
///
/// Her teasing is only ever about using the app (forgetting to log, staying
/// up late). Calories over the goal, weight and body fat are the user's
/// wellbeing: there she is always gentle and never comments on the body.
/// Deterministic, so the same situation always gives the same line.
({String text, FoxMood mood}) foxLine({
  required int hour,
  required int entriesToday,
  required double calories,
  required double calorieGoal,
}) {
  if (hour >= 23 || hour < 4) {
    return (
      text: '都這麼晚了還不睡？……記完就快去休息啦，笨蛋。',
      mood: FoxMood.gentle,
    );
  }
  if (calorieGoal > 0 && calories > calorieGoal) {
    return (
      text: '今天吃得比目標多一點，沒關係的。明天照計畫來就好，本神使陪你。',
      mood: FoxMood.gentle,
    );
  }
  if (entriesToday == 0) {
    return hour < 11
        ? (text: '老大早安～早餐吃了沒？吃了要跟本神使報告喔。', mood: FoxMood.happy)
        : (text: '欸～今天一筆都還沒記？真拿你沒辦法呢，快去記一下～', mood: FoxMood.smug);
  }
  if (entriesToday < 3) {
    return (text: '有在記嘛，哼哼，本神使就勉強誇你一下～', mood: FoxMood.smug);
  }
  return (text: '今天記得很勤快嘛……才、才不是在誇你喔！', mood: FoxMood.happy);
}

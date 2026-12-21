/// Identity of 狐吃 (owned by Oufei). Changed in 1.7.0 from the earlier
/// "食記 Claude 版" identity (app.claudebuild.shiji, %APPDATA%\ClaudeBuild\Shiji);
/// Windows data is moved over automatically on first start, see
/// AppDatabase.migrateLegacyWindowsData.
///   Android applicationId : dev.oufei.huchi
///   Windows data folder   : %APPDATA%\Oufei\Huchi
///   Return deep link      : huchi://auth/return
abstract final class AppInfo {
  static const name = '狐吃';
  static const version = '1.15.0';
  static const returnScheme = 'huchi';
  static const returnLink = '$returnScheme://auth/return';
}

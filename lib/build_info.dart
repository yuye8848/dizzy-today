// Build identity for the archive guard (build24). Bump together
// with the versionCode in pubspec.yaml on every delivered build:
// the guard compares this constant against the value it stored on
// the previous launch to detect a version change (auto-backup,
// item D) without depending on a platform package-info channel.
const int kAppBuild = 27;

# Repository Guidelines

## Project Structure & Module Organization

This Flutter client for Движж targets Android and iOS. `lib/main.dart` starts the app. `lib/app/` assembles dependencies, routes, and the root widget. `lib/design_system/` owns the theme and reusable UI primitives. Keep platform settings in `android/` and `ios/`.

Add product code under `lib/features/<feature>/`. Use `presentation/` for screens and state, `domain/` for Dart models and repository interfaces, and `data/` for DTOs, mapping, and repository implementations. Keep domain code independent of Flutter, Riverpod, and HTTP. Add cross-feature infrastructure under `lib/core/` when it has a concrete consumer. See [README.md](README.md) for module ownership and API mapping rules.

## Build, Test, and Development Commands

- `flutter pub get` resolves dependencies from the manifest and lock file.
- `flutter devices` lists targets. `flutter run -d <device-id>` launches the app.
- `dart format --output=none --set-exit-if-changed lib test` checks formatting.
- `flutter analyze` runs static analysis with `flutter_lints`.
- `flutter test` runs the Dart and widget tests. `flutter build apk --debug` builds an Android APK.

## Coding Style & Naming

Use the Dart formatter, including its two-space indentation. Name files and directories in `snake_case`, types in `UpperCamelCase`, and members in `lowerCamelCase`. Use Riverpod to provide dependencies and go_router to register routes. Keep route handlers and widgets focused on presentation. Build shared controls from standard Flutter widgets and apply colors and typography through the theme.

## Testing

Mirror the layout of `lib/` under `test/` and name files `*_test.dart`. Use `flutter_test` for widget and unit tests. Test domain rules and DTO mappings with fixtures, and override repository providers in screen tests. Run formatting, analysis, and tests before opening a pull request.

## Commits & Pull Requests

Use a short imperative subject that names the change. Keep pull requests focused and describe the behavior, verification performed, and any API or platform changes. Link the issue when one exists. Include screenshots for visible changes.

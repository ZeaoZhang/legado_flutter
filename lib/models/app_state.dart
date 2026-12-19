/// Represents the current state of the application
///
/// This enum defines all possible states the application can be in,
/// allowing proper state management and transition handling.
enum AppState {
  /// App is initializing (loading configuration, setting up services)
  initializing,

  /// App is running normally
  running,

  /// App is in background
  background,

  /// App is inactive (e.g., during system dialogs)
  inactive,

  /// App is terminating
  terminating,

  /// App is in error state
  error,
}

/// Extension methods for AppState
extension AppStateExtension on AppState {
  /// Whether the app is in a state where it can process user interactions
  bool get isInteractive => this == AppState.running;

  /// Whether the app is in a transitional state
  bool get isTransitional =>
      this == AppState.initializing ||
      this == AppState.terminating ||
      this == AppState.inactive;

  /// Whether the app is in an error state
  bool get hasError => this == AppState.error;

  /// Human-readable description of the state
  String get description {
    switch (this) {
      case AppState.initializing:
        return 'Initializing';
      case AppState.running:
        return 'Running';
      case AppState.background:
        return 'Background';
      case AppState.inactive:
        return 'Inactive';
      case AppState.terminating:
        return 'Terminating';
      case AppState.error:
        return 'Error';
    }
  }
}

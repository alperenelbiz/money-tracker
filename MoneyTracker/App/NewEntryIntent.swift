import AppIntents

/// "Yeni hareket", run by the Control Center control. Compiled into the app
/// and the widget: the system opens the app and runs it there, and
/// `FinanceView` shows the form before the app comes forward. An
/// `OpenURLIntent` returned from the widget's process did not open the app.
struct NewEntryIntent: AppIntent, TargetContentProvidingIntent {
    static let title: LocalizedStringResource = "Yeni hareket"
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult { .result() }
}

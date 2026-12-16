using System.Windows;

namespace Sokiable.App;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        // One Sokiable per user session: a second launch just exits.
        using var single = new Mutex(initiallyOwned: true, @"Local\Sokiable.SingleInstance", out var first);
        if (!first) return;

        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        using var host = new AppHost();
        app.DispatcherUnhandledException += (_, e) =>
        {
            MessageBox.Show(e.Exception.Message, "Sokiable", MessageBoxButton.OK, MessageBoxImage.Warning);
            e.Handled = true;   // a failed lookup shouldn't take the tray app down
        };
        app.Run();
    }
}

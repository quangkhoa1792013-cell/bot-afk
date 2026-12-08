using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
using Avalonia;
using Avalonia.Logging;
using Avalonia.Rendering;
using Consolonia;
using Microsoft.Win32.SafeHandles;

namespace MinecraftClient.Tui
{
    internal sealed class TuiTerminalSession : IDisposable
    {
        private readonly string? _originalSettings;
        private int _started;

        internal TuiTerminalSession()
        {
            if (Console.IsInputRedirected || Console.IsOutputRedirected)
                throw new NotSupportedException(Translations.mcc_tui_terminal_unsupported);

            if (OperatingSystem.IsWindows())
                return;

            var output = Console.Out;
            _originalSettings = RunStty("-g");
            if (string.IsNullOrEmpty(_originalSettings))
                throw new NotSupportedException(Translations.mcc_tui_terminal_unsupported);

            // Consolonia uses a blocking cursor position query to measure emoji width.
            // Check for a reply before it starts reading or enables alternate-screen modes.
            try
            {
                if (RunStty("-icanon", "-echo", "min", "0", "time", "5") == null || !HasCursorPositionReply(output))
                    throw new NotSupportedException(Translations.mcc_tui_terminal_unsupported);
            }
            finally
            {
                RunStty(_originalSettings);
            }
        }

        internal void Start()
        {
            _started = 1;
            AppDomain.CurrentDomain.ProcessExit += OnProcessExit;
            AppDomain.CurrentDomain.UnhandledException += OnUnhandledException;
        }

        private void OnProcessExit(object? sender, EventArgs e) => Dispose();

        private void OnUnhandledException(object sender, UnhandledExceptionEventArgs e)
        {
            if (e.IsTerminating)
                Dispose();
        }

        internal static AppBuilder Configure(AppBuilder builder)
        {
            return builder.UseConsolonia()
                .UseAutoDetectedConsole()
                .AfterPlatformServicesSetup(_ =>
                {
                    // Curses replaces the pixel buffer on the UI thread before notifying
                    // the renderer to resize its cache. Keep frames on that thread too.
                    AvaloniaLocator.CurrentMutable.Bind<IRenderTimer>()
                        .ToConstant(new UiThreadRenderTimer(60));
                })
                .LogToTrace(LogEventLevel.Error);
        }

        private static bool HasCursorPositionReply(TextWriter output)
        {
            output.Write("\x1b[6n");
            output.Flush();

            // The regular .NET console input wrapper changes the terminal read settings.
            using var input = new FileStream(new SafeFileHandle(IntPtr.Zero, ownsHandle: false), FileAccess.Read);
            var deadline = Stopwatch.StartNew();
            Span<byte> reply = stackalloc byte[32];
            int length = 0;
            while (length < reply.Length && deadline.ElapsedMilliseconds < 700)
            {
                int read = input.Read(reply[length..]);
                if (read == 0)
                    return false;

                length += read;
                var bytes = reply[..length];
                int start = bytes.IndexOf("\x1b["u8);
                if (start >= 0)
                {
                    var coordinates = bytes[(start + 2)..];
                    int end = coordinates.IndexOf((byte)'R');
                    int separator = coordinates.IndexOf((byte)';');
                    if (separator > 0 && end > separator + 1 &&
                        int.TryParse(coordinates[..separator], out int row) && row > 0 &&
                        int.TryParse(coordinates[(separator + 1)..end], out int column) && column > 0)
                        return true;
                }
            }

            return false;
        }

        private static string? RunStty(params string[] arguments)
        {
            var info = new ProcessStartInfo("stty")
            {
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            foreach (string argument in arguments)
                info.ArgumentList.Add(argument);

            using var process = Process.Start(info);
            if (process == null)
                return null;
            if (!process.WaitForExit(500))
            {
                process.Kill();
                return null;
            }
            return process.ExitCode == 0 ? process.StandardOutput.ReadToEnd().Trim() : null;
        }

        public void Dispose()
        {
            if (Interlocked.Exchange(ref _started, 0) == 0)
                return;

            AppDomain.CurrentDomain.ProcessExit -= OnProcessExit;
            AppDomain.CurrentDomain.UnhandledException -= OnUnhandledException;

            try
            {
                if (_originalSettings != null)
                    RunStty(_originalSettings);
            }
            finally
            {
                Console.Out.Write("\x1b[?1000;1001;1002;1003;1004;1005;1006;1015;1016;2004l" +
                                  "\x1b[?1l\x1b>\x1b[?1049l\x1b(B\x1b[0m\x1b[?7h\x1b[?25h");
                Console.Out.Flush();
            }
        }
    }
}

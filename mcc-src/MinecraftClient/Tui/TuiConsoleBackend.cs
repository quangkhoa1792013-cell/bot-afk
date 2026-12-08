using System;
using System.Threading;
using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Threading;
using Consolonia;

namespace MinecraftClient.Tui
{
    /// <summary>
    /// Console backend that uses Avalonia/Consolonia for a full-screen TUI.
    /// Avalonia Dispatcher runs on the main thread; MCC logic runs on background threads.
    /// </summary>
    public class TuiConsoleBackend : IConsoleBackend
    {
        public event EventHandler<string>? MessageReceived;
        public event EventHandler<ConsoleInputBuffer>? OnInputChange;

        private MainTuiView? _view;

        public bool DisplayUserInput { get; set; } = true;

        internal static TuiConsoleBackend? Instance { get; private set; }

        private Program.StartupState? _pendingStartupState;
        private readonly ManualResetEventSlim _viewReady = new(false);

        /// <summary>
        /// Initializes the Avalonia app and starts the main UI loop.
        /// This blocks the calling thread until the TUI exits.
        /// Before blocking, it starts MCC's remaining initialization on a background thread.
        /// </summary>
        internal int RunTuiMainLoop(string[] args, Program.StartupState startupState)
        {
            using var terminal = new TuiTerminalSession();
            Instance = this;
            _pendingStartupState = startupState;

            void OnCancelKeyPress(object? sender, ConsoleCancelEventArgs e)
            {
                e.Cancel = true;
                var view = _view;
                if (view != null)
                    Dispatcher.UIThread.Post(() => view.HandleCtrlC());
            }

            System.Console.CancelKeyPress += OnCancelKeyPress;
            try
            {
                terminal.Start();
                AppBuilder builder = TuiTerminalSession.Configure(AppBuilder.Configure<MccTuiApp>());

                new Thread(() =>
                {
                    _viewReady.Wait();
                    if (!_shutdownRequested)
                        ContinueMccStartup(args);
                })
                { Name = "MCC-Main", IsBackground = true }.Start();

                return builder.StartWithConsoleLifetime(Array.Empty<string>());
            }
            finally
            {
                _shutdownRequested = true;
                _viewReady.Set();
                System.Console.CancelKeyPress -= OnCancelKeyPress;
                Instance = null;
            }
        }

        private static void ContinueMccStartup(string[] args)
        {
            try
            {
                var instance = Instance;
                if (instance?._pendingStartupState is { } state)
                {
                    instance._pendingStartupState = null;
                    if (!Program.ProcessStartupState(state))
                        return;
                }

                Program.RunStartupSequence(args);
            }
            catch (Exception ex)
            {
                ConsoleIO.WriteLineFormatted($"§c[MCC] Fatal: {ex.Message}");
            }
        }

        internal void SetView(MainTuiView view)
        {
            _view = view;
            _viewReady.Set();
        }

        internal MainTuiView? GetView() => _view;

        public void Init()
        {
        }

        public void WriteLine(string text)
        {
            var view = _view;
            if (view == null)
            {
                System.Console.WriteLine(text);
                return;
            }

            if (Dispatcher.UIThread.CheckAccess())
                view.AppendLogLine(text);
            else
                Dispatcher.UIThread.Post(() => view.AppendLogLine(text));
        }

        public void WriteLineFormatted(string text)
        {
            var view = _view;
            if (view == null)
            {
                System.Console.WriteLine(Scripting.ChatBot.GetVerbatim(text));
                return;
            }

            if (Dispatcher.UIThread.CheckAccess())
                view.AppendFormattedLogLine(text);
            else
                Dispatcher.UIThread.Post(() => view.AppendFormattedLogLine(text));
        }

        public void BeginReadThread()
        {
        }

        public void StopReadThread()
        {
            DismissOverlay();
        }

        /// <summary>
        /// Close any open overlay (e.g. inventory) so the user can interact
        /// with the main console again. Safe to call from any thread.
        /// </summary>
        internal void DismissOverlay()
        {
            var view = _view;
            if (view == null) return;

            if (Dispatcher.UIThread.CheckAccess())
            {
                view.HideOverlay();
            }
            else
            {
                Dispatcher.UIThread.Post(() => view.HideOverlay());
            }
        }

        public string RequestImmediateInput()
        {
            if (_shutdownRequested)
            {
                Thread.Sleep(Timeout.Infinite);
                return string.Empty;
            }

            var mre = new ManualResetEventSlim(false);
            string? result = null;

            void Handler(object? sender, string e)
            {
                result = e;
                mre.Set();
            }

            MessageReceived += Handler;
            mre.Wait();
            MessageReceived -= Handler;

            return result ?? string.Empty;
        }

        public string? ReadPassword()
        {
            return RequestImmediateInput();
        }

        public void ClearInputBuffer()
        {
            if (_view == null) return;
            if (Dispatcher.UIThread.CheckAccess())
                _view.ClearInput();
            else
                Dispatcher.UIThread.Post(() => _view?.ClearInput());
        }

        public void ClearScreen()
        {
            if (_view == null) return;
            if (Dispatcher.UIThread.CheckAccess())
                _view.ClearLog();
            else
                Dispatcher.UIThread.Post(() => _view?.ClearLog());
        }

        public void SetInputVisible(bool visible)
        {
        }

        public void SetBackreadBufferLimit(int limit)
        {
        }

        public void Shutdown() => Shutdown(0);

        internal void Shutdown(int exitCode)
        {
            _shutdownRequested = true;
            if (Application.Current?.ApplicationLifetime is IControlledApplicationLifetime lifetime)
                Dispatcher.UIThread.Post(() => lifetime.Shutdown(exitCode));
        }

        private volatile bool _shutdownRequested;

        /// <summary>
        /// Called from the TUI view when user presses Enter in the command input.
        /// Always fires MessageReceived so that both the normal read-thread path
        /// and RequestImmediateInput (used by offline prompt) receive the input.
        /// </summary>
        internal void OnCommandSubmitted(string command)
        {
            MessageReceived?.Invoke(this, command);
        }

        /// <summary>
        /// Called from the TUI view when user types in the command input.
        /// </summary>
        internal void OnInputChanged(string text, int cursorPos)
        {
            OnInputChange?.Invoke(this, new ConsoleInputBuffer(text, cursorPos));
        }

        internal void UpdateSuggestions(CommandSuggestion[] suggestions, (int Start, int End) range)
        {
            var view = _view;
            if (view == null) return;

            if (Dispatcher.UIThread.CheckAccess())
                view.UpdateSuggestions(suggestions, range);
            else
                Dispatcher.UIThread.Post(() => view.UpdateSuggestions(suggestions, range));
        }

        internal void ClearSuggestions()
        {
            var view = _view;
            if (view == null) return;

            if (Dispatcher.UIThread.CheckAccess())
                view.ClearSuggestions();
            else
                Dispatcher.UIThread.Post(() => view.ClearSuggestions());
        }
    }
}

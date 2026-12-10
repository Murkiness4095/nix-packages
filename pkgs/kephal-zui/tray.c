// StatusNotifier tray for kephal-zui.
//
// GTK owns the icon and menu here; the Vulkan GUI owns the window. The GUI
// spawns this helper and speaks one-byte commands over stdin/stdout:
// `s` (show) and `q` (quit) go out, `x` (exit) comes in.
#include <gtk/gtk.h>
#include <libayatana-appindicator/app-indicator.h>
#include <locale.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static AppIndicator *indicator;

static const char *tr(const char *en, const char *zh) {
    const char *lang = getenv("LC_ALL");
    if (!lang || !*lang) lang = getenv("LC_MESSAGES");
    if (!lang || !*lang) lang = getenv("LANG");
    return lang && strncmp(lang, "zh", 2) == 0 ? zh : en;
}

static void emit(char command) {
    ssize_t ignored = write(STDOUT_FILENO, &command, 1);
    (void)ignored;
}

static void on_show(GtkMenuItem *item, gpointer data) {
    (void)item;
    (void)data;
    emit('s');
}

static void on_quit(GtkMenuItem *item, gpointer data) {
    (void)item;
    (void)data;
    emit('q');
    gtk_main_quit();
}

static gboolean on_stdin(GIOChannel *channel, GIOCondition condition, gpointer data) {
    (void)data;
    if (condition & (G_IO_HUP | G_IO_ERR | G_IO_NVAL)) {
        gtk_main_quit();
        return FALSE;
    }
    char buf[64];
    gsize n = 0;
    GError *error = NULL;
    GIOStatus status = g_io_channel_read_chars(channel, buf, sizeof buf, &n, &error);
    if (error) g_error_free(error);
    if (status == G_IO_STATUS_EOF) {
        gtk_main_quit();
        return FALSE;
    }
    for (gsize i = 0; i < n; i++) {
        if (buf[i] == 'x') {
            gtk_main_quit();
            return FALSE;
        }
    }
    return TRUE;
}

int main(int argc, char **argv) {
    setlocale(LC_ALL, "");
    gtk_init(&argc, &argv);

    indicator = app_indicator_new("kephal-zui", "kephal-zui", APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
    app_indicator_set_status(indicator, APP_INDICATOR_STATUS_ACTIVE);
    app_indicator_set_title(indicator, "Kephal ZUI");

    GtkWidget *menu = gtk_menu_new();
    GtkWidget *show = gtk_menu_item_new_with_label(tr("Show Kephal", "显示 Kephal"));
    GtkWidget *quit = gtk_menu_item_new_with_label(tr("Quit", "退出"));
    g_signal_connect(show, "activate", G_CALLBACK(on_show), NULL);
    g_signal_connect(quit, "activate", G_CALLBACK(on_quit), NULL);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), show);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit);
    gtk_widget_show_all(menu);
    app_indicator_set_menu(indicator, GTK_MENU(menu));

    GIOChannel *in = g_io_channel_unix_new(STDIN_FILENO);
    g_io_add_watch(in, G_IO_IN | G_IO_HUP | G_IO_ERR, on_stdin, NULL);
    gtk_main();
    g_io_channel_unref(in);
    return 0;
}

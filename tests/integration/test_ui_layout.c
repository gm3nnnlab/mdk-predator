/*
 * UI layout tests
 *
 * The PortaPack app needs the Mayhem firmware headers to compile, so these
 * tests read widget rectangles from app/mdk_predator_app.hpp as text and check
 * that each one is visible and that none cover each other. The color checks
 * read the source as text for the same reason.
 */

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define HEADER_PATH "app/mdk_predator_app.hpp"
#define SOURCE_PATH "app/mdk_predator_app.cpp"

/* Mayhem draws a 16px status bar above the view on the 240x320 display */
#define VIEW_WIDTH 240
#define VIEW_HEIGHT (320 - 16)
#define CHAR_WIDTH 8
#define LINE_HEIGHT 16

#define EXPECTED_VIEWS 6
#define MAX_WIDGETS 16
#define NAME_SIZE 64
#define LINE_SIZE 256

typedef struct {
    char name[NAME_SIZE];
    int x, y, w, h;
    bool is_console;
    bool uses_header_color;
} widget_t;

typedef struct {
    char name[NAME_SIZE];
    widget_t widgets[MAX_WIDGETS];
    size_t count;
} view_t;

static view_t views[EXPECTED_VIEWS];
static size_t view_count = 0;
static bool parse_ok = true;

/* Test counter */
static int tests_passed = 0;
static int tests_failed = 0;

/* Test helper macros */
#define TEST_ASSERT(condition, message) do { \
    if (condition) { \
        printf("  ✓ %s\n", message); \
        tests_passed++; \
    } else { \
        printf("  ✗ %s\n", message); \
        tests_failed++; \
    } \
} while(0)

#define RUN_TEST(test_func) do { \
    printf("\n[TEST] %s\n", #test_func); \
    test_func(); \
} while(0)

/* Reads count comma-separated values, each a number or a product like 2 * 16 */
static bool parse_values(const char* text, int* values, size_t count) {
    const char* p = text + strspn(text, " {");

    for (size_t i = 0; i < count; i++) {
        char* end = NULL;
        long value = strtol(p, &end, 10);
        if (end == p) return false;
        p = end + strspn(end, " ");

        while (*p == '*') {
            p++;
            long factor = strtol(p, &end, 10);
            if (end == p) return false;
            value *= factor;
            p = end + strspn(end, " ");
        }

        values[i] = (int)value;
        if (i + 1 < count) {
            if (*p != ',') return false;
            p++;
        }
    }
    return *p == '}';
}

static widget_t* add_widget(const char* name) {
    if (view_count == 0 || views[view_count - 1].count >= MAX_WIDGETS) {
        parse_ok = false;
        return NULL;
    }
    view_t* view = &views[view_count - 1];
    widget_t* widget = &view->widgets[view->count++];
    snprintf(widget->name, sizeof(widget->name), "%s", name);
    return widget;
}

static void parse_label(const char* line) {
    int pos[2];
    const char* open = strchr(line, '"');
    const char* close = open ? strchr(open + 1, '"') : NULL;
    widget_t* widget = add_widget("label");

    if (!widget || !close || !parse_values(line, pos, 2)) {
        parse_ok = false;
        return;
    }
    widget->x = pos[0];
    widget->y = pos[1];
    widget->w = (int)(close - open - 1) * CHAR_WIDTH;
    widget->h = LINE_HEIGHT;
    widget->uses_header_color = strstr(close, ", HEADER_COLOR }") != NULL;
}

static void parse_widget(const char* type, const char* name, const char* rect_line) {
    int rect[4];
    widget_t* widget = add_widget(name);

    if (!widget || !parse_values(rect_line, rect, 4)) {
        parse_ok = false;
        return;
    }
    widget->x = rect[0];
    widget->y = rect[1];
    widget->w = rect[2];
    widget->h = rect[3];
    widget->is_console = strcmp(type, "Console") == 0;
}

static bool load_header(void) {
    char line[LINE_SIZE];
    char type[NAME_SIZE];
    char name[NAME_SIZE];
    FILE* file = fopen(HEADER_PATH, "r");
    if (!file) return false;

    while (fgets(line, sizeof(line), file)) {
        if (sscanf(line, "class %63[A-Za-z] : public View", name) == 1 && strchr(line, ':')) {
            if (view_count >= EXPECTED_VIEWS) {
                parse_ok = false;
                break;
            }
            snprintf(views[view_count++].name, NAME_SIZE, "%s", name);
        } else if (strstr(line, "{ { ") && strchr(line, '"')) {
            parse_label(line);
        } else if (sscanf(line, " %63[A-Za-z] %63[a-z_] {", type, name) == 2 &&
                   (strcmp(type, "Button") == 0 || strcmp(type, "Text") == 0 ||
                    strcmp(type, "Console") == 0)) {
            if (!fgets(line, sizeof(line), file)) {
                parse_ok = false;
                break;
            }
            parse_widget(type, name, line);
        }
    }

    fclose(file);
    return parse_ok;
}

static bool overlaps(const widget_t* a, const widget_t* b) {
    return a->x < b->x + b->w && b->x < a->x + a->w &&
           a->y < b->y + b->h && b->y < a->y + a->h;
}

static void test_all_views_are_read(void) {
    TEST_ASSERT(view_count == EXPECTED_VIEWS, "header declares all six views");
    for (size_t v = 0; v < view_count; v++) {
        size_t consoles = 0;
        for (size_t i = 0; i < views[v].count; i++) {
            if (views[v].widgets[i].is_console) consoles++;
        }
        TEST_ASSERT(consoles == 1 && views[v].count > 5, views[v].name);
    }
}

static void test_widgets_are_on_screen(void) {
    char message[LINE_SIZE];
    for (size_t v = 0; v < view_count; v++) {
        for (size_t i = 0; i < views[v].count; i++) {
            const widget_t* w = &views[v].widgets[i];
            snprintf(message, sizeof(message), "%.63s.%.63s is on screen (y %d to %d)",
                     views[v].name, w->name, w->y, w->y + w->h);
            TEST_ASSERT(w->x >= 0 && w->y >= 0 && w->w > 0 && w->h > 0 &&
                        w->x + w->w <= VIEW_WIDTH && w->y + w->h <= VIEW_HEIGHT, message);
        }
    }
}

static void test_widgets_do_not_overlap(void) {
    char message[LINE_SIZE];
    for (size_t v = 0; v < view_count; v++) {
        bool clear = true;
        for (size_t i = 0; i < views[v].count; i++) {
            for (size_t j = i + 1; j < views[v].count; j++) {
                const widget_t* a = &views[v].widgets[i];
                const widget_t* b = &views[v].widgets[j];
                if (overlaps(a, b)) {
                    printf("    %s covers %s\n", b->name, a->name);
                    clear = false;
                }
            }
        }
        snprintf(message, sizeof(message), "%.63s has no overlapping widgets", views[v].name);
        TEST_ASSERT(clear, message);
    }
}

static void test_console_holds_whole_lines(void) {
    char message[LINE_SIZE];
    for (size_t v = 0; v < view_count; v++) {
        for (size_t i = 0; i < views[v].count; i++) {
            const widget_t* w = &views[v].widgets[i];
            if (!w->is_console) continue;
            snprintf(message, sizeof(message), "%.63s console height is whole lines", views[v].name);
            TEST_ASSERT(w->h % LINE_HEIGHT == 0, message);
        }
    }
}

static void test_headings_use_header_color(void) {
    char message[LINE_SIZE];
    for (size_t v = 0; v < view_count; v++) {
        const widget_t* heading = &views[v].widgets[0];
        snprintf(message, sizeof(message), "%.63s heading uses HEADER_COLOR", views[v].name);
        TEST_ASSERT(strcmp(heading->name, "label") == 0 && heading->y == 0 &&
                    heading->uses_header_color, message);
    }
}

static void test_notices_use_accent_color(void) {
    char line[LINE_SIZE];
    char previous[LINE_SIZE] = "";
    char message[LINE_SIZE];
    char scope[NAME_SIZE];
    char method[NAME_SIZE];
    int demo_notices[EXPECTED_VIEWS] = {0};
    int failed_starts[EXPECTED_VIEWS] = {0};
    size_t current = EXPECTED_VIEWS; /* no constructor open */
    bool in_style = false;
    bool style_is_accent = false;
    int line_number = 0;

    FILE* file = fopen(SOURCE_PATH, "r");
    TEST_ASSERT(file != NULL, "app source can be read");
    if (!file) return;

    while (fgets(line, sizeof(line), file)) {
        line_number++;
        if (strstr(line, "Style s_notice_style{")) in_style = true;
        if (in_style && strstr(line, ".foreground = ACCENT_COLOR")) style_is_accent = true;
        if (strstr(line, "};")) in_style = false;

        if (sscanf(line, "%63[A-Za-z]::%63[A-Za-z](NavigationView", scope, method) == 2 &&
            strcmp(scope, method) == 0) {
            for (size_t v = 0; v < view_count; v++) {
                if (strcmp(views[v].name, scope) == 0) current = v;
            }
        } else if (line[0] == '}') {
            current = EXPECTED_VIEWS;
        }

        bool is_demo = strstr(line, "text_status.set(DEMO_STATUS)") != NULL;
        bool is_failure = strstr(line, "text_status.set(\"Status: Init failed\")") != NULL;
        if (is_demo || is_failure) {
            if (current < EXPECTED_VIEWS) {
                demo_notices[current] += is_demo;
                failed_starts[current] += is_failure;
            }
            snprintf(message, sizeof(message), "%s on line %d uses the notice style",
                     is_demo ? "DEMO notice" : "failed start", line_number);
            TEST_ASSERT(strstr(previous, "text_status.set_style(&s_notice_style)") != NULL, message);
        }
        snprintf(previous, sizeof(previous), "%s", line);
    }
    fclose(file);

    TEST_ASSERT(style_is_accent, "notice style is ACCENT_COLOR");
    for (size_t v = 0; v < view_count; v++) {
        bool is_menu = strcmp(views[v].name, "MDKPredatorView") == 0;
        snprintf(message, sizeof(message), "%.63s shows only its own notice (%s)",
                 views[v].name, is_menu ? "failed start" : "DEMO");
        TEST_ASSERT(demo_notices[v] == (is_menu ? 0 : 1) &&
                    failed_starts[v] == (is_menu ? 1 : 0), message);
    }
}

int main(void) {
    printf("=== UI Layout Tests ===\n");

    if (!load_header()) {
        printf("Could not read widget layout from %s\n", HEADER_PATH);
        return 1;
    }

    RUN_TEST(test_all_views_are_read);
    RUN_TEST(test_widgets_are_on_screen);
    RUN_TEST(test_widgets_do_not_overlap);
    RUN_TEST(test_console_holds_whole_lines);
    RUN_TEST(test_headings_use_header_color);
    RUN_TEST(test_notices_use_accent_color);

    printf("\nPassed: %d, Failed: %d\n", tests_passed, tests_failed);
    return tests_failed > 0 ? 1 : 0;
}

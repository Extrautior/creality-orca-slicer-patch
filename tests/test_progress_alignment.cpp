// Regression tests for the Creality progress-alignment planner (src/libslic3r/GCode/ProgressAlignment.hpp).
// Build against a patched source tree, e.g.:
//   cl /std:c++17 /EHsc /O2 /I <orca>/src tests/test_progress_alignment.cpp
//   g++ -std=c++17 -O2 -I <orca>/src tests/test_progress_alignment.cpp
//
// A synthetic G-code is described by lines (bytes) and moves (line, estimated seconds). The firmware model
// is Creality's: left = elapsed * (1 - p) / p with p = bytes read / file size, elapsed = real printing time.
// "Real" time is the estimated time times a speed factor, plus optional unmodelled extra time.
#include "libslic3r/GCode/ProgressAlignment.hpp"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <string>
#include <vector>

using namespace Slic3r::ProgressAlignment;

static int g_failures = 0;
#define CHECK(cond, ...) do { if (!(cond)) { ++g_failures; std::printf("FAIL %s:%d: ", __FILE__, __LINE__); std::printf(__VA_ARGS__); std::printf("\n"); } } while (0)

struct Synthetic
{
    std::vector<size_t> line_bytes; // bytes per line, newline included
    std::vector<Move>   moves;      // 1-based line ids, as Orca attributes time (a swap's time lands on the next move)
    std::vector<unsigned> exec_line; // where the firmware actually spends each move's time (the T line for a swap)
    size_t              header = 0; // lines before the first move (thumbnails, start G-code)
    size_t              tail   = 0; // bytes after the last line (config block)

    unsigned add_line(size_t bytes) { line_bytes.push_back(bytes); return unsigned(line_bytes.size()); }
    void add_move(size_t bytes, double seconds) { const unsigned l = add_line(bytes); moves.push_back({ l, seconds }); exec_line.push_back(l); }
    // A filament change: a T line and a few change lines (no time), then the first move carries the swap time.
    void add_swap(double swap_seconds, size_t next_move_bytes = 40)
    {
        const unsigned t_line = add_line(4);
        for (int i = 0; i < 3; ++i) add_line(30);
        add_move(next_move_bytes, swap_seconds + 0.05);
        exec_line.back() = t_line;
    }
    std::vector<size_t> ends() const
    {
        std::vector<size_t> e; size_t s = 0;
        for (size_t b : line_bytes) { s += b; e.push_back(s); }
        return e;
    }
};

// Applies a plan: new line ends with the padding lines inserted.
static std::vector<size_t> apply(const std::vector<size_t>& line_bytes, const Plan& plan, size_t pad_bytes, std::vector<unsigned>& new_id)
{
    std::vector<size_t> out; new_id.assign(line_bytes.size() + 1, 0);
    for (unsigned id = 1; id <= line_bytes.size(); ++id) {
        out.push_back(line_bytes[id - 1]);
        new_id[id] = unsigned(out.size());
        auto it = plan.padding_lines.find(id);
        if (it != plan.padding_lines.end())
            for (size_t i = 0; i < it->second; ++i) out.push_back(pad_bytes);
    }
    return out;
}

struct Errors { double worst_under_at_s = 0; double max_under_s = 0, max_over_s = 0, mean_abs_s = 0; double zero_while_remaining_s = 0; double max_jump_up_s = 0; };

// Runs the print in real time and samples the firmware estimate at every move boundary.
// real(t_est) maps estimated elapsed time to real elapsed printing time.
static Errors evaluate(const std::vector<size_t>& line_bytes, const std::vector<Move>& moves, const std::vector<unsigned>& exec_line,
                       size_t tail, const std::function<double(double, size_t)>& real_duration, const char* label = nullptr)
{
    std::vector<size_t> ends; size_t s = 0; for (size_t b : line_bytes) { s += b; ends.push_back(s); }
    const double size = double(s + tail);
    double real_total = 0; for (size_t i = 0; i < moves.size(); ++i) real_total += real_duration(moves[i].duration, i);
    // Before printing time reaches the header's share of the job, p is dominated by bytes that took no
    // time (thumbnails, start G-code); no padding can undo bytes already read, so that window is scored apart.
    const double header_share = double(ends[moves.front().line_id - 1]) / size;
    const double warmup = std::max(60.0, 2.0 * header_share * real_total);
    Errors e; double t = 0, sum = 0, prev_fw = -1; size_t n = 0;
    for (size_t i = 0; i < moves.size(); ++i) {
        const double d = real_duration(moves[i].duration, i);
        // While an operation runs, the file position sits at the end of the line that causes it.
        const double p = double(ends[exec_line[i] - 1]) / size;
        for (int k = 0; k <= 4; ++k) {
            const double tt = t + d * k / 4.0;
            if (tt < warmup) continue;
            const double fw = firmware_left_time(tt, p), truth = real_total - tt, err = fw - truth;
            if (err < e.max_under_s) { e.max_under_s = err; e.worst_under_at_s = tt; }
            e.max_over_s = std::max(e.max_over_s, err);
            sum += std::fabs(err); ++n;
            if (fw < 1.0 && truth > e.zero_while_remaining_s) e.zero_while_remaining_s = truth;
            if (prev_fw >= 0) e.max_jump_up_s = std::max(e.max_jump_up_s, fw - prev_fw);
            prev_fw = fw;
        }
        t += d;
    }
    e.mean_abs_s = n ? sum / n : 0;
    if (label) std::printf("  %s: worst under %.1f min at %.1f of %.1f min\n", label, e.max_under_s / 60, e.worst_under_at_s / 60, real_total / 60);
    return e;
}

static std::vector<Move> remap(const std::vector<Move>& moves, const std::vector<unsigned>& new_id)
{
    std::vector<Move> out(moves);
    for (Move& m : out) m.line_id = new_id[m.line_id];
    return out;
}
static std::vector<unsigned> remap(const std::vector<unsigned>& lines, const std::vector<unsigned>& new_id)
{
    std::vector<unsigned> out(lines);
    for (unsigned& l : out) l = new_id[l];
    return out;
}

// Multicolour print whose colour detail sits in the top layers: bytes say "nearly done" long before the
// swaps are. This is the reported symptom: the countdown reaches ~0 with many minutes still to print.
static Synthetic late_swaps_print()
{
    Synthetic g;
    for (int i = 0; i < 64; ++i) g.add_line(500);  // thumbnails and header, about Orca's 32 KB for the Hi
    g.add_move(60, 30.0);                          // start purge line
    for (int layer = 0; layer < 400; ++layer) {
        const bool top = layer >= 360;
        const int moves = top ? 40 : 400;
        for (int m = 0; m < moves; ++m) g.add_move(32, 0.03);
        if (top && layer % 2 == 0) g.add_swap(105.0);
    }
    g.tail = 40000;
    return g;
}

static void test_padding_line_format()
{
    const std::string line = padding_line(128);
    CHECK(line.size() == 128, "padding line is %zu bytes", line.size());
    CHECK(line[0] == ';' && line.back() == '\n', "padding line must be a single comment line");
    CHECK(line.find('\n') == line.size() - 1, "padding line must contain one newline");
}

static void test_uniform_file_needs_no_padding()
{
    Synthetic g;
    for (int i = 0; i < 20000; ++i) g.add_move(40, 0.05);
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    CHECK(plan.valid(), "plan expected");
    CHECK(plan.factor <= 1.0 + 1e-9, "uniform file chose factor %.2f", plan.factor);
    CHECK(plan.added_bytes == 0, "uniform file got %zu padding bytes", plan.added_bytes);
}

static void test_late_swaps_countdown_no_longer_hits_zero()
{
    const Synthetic g = late_swaps_print();
    const auto same = [](double d, size_t) { return d; };
    const Errors before = evaluate(g.line_bytes, g.moves, g.exec_line, g.tail, same, "before");
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    std::vector<unsigned> ids;
    const auto padded = apply(g.line_bytes, plan, 128, ids);
    const Errors after = evaluate(padded, remap(g.moves, ids), remap(g.exec_line, ids), g.tail, same, "after");
    std::printf("late swaps: before under %.1f min, zero with %.1f min left; after under %.1f min, over %.1f min, mean %.1f min, factor %.2f, +%.0f%%\n",
                before.max_under_s / 60, before.zero_while_remaining_s / 60, after.max_under_s / 60, after.max_over_s / 60,
                after.mean_abs_s / 60, plan.factor, 100.0 * plan.added_bytes / g.ends().back());
    CHECK(before.max_under_s < -15 * 60, "fixture must reproduce a large underestimate (%.1f min)", before.max_under_s / 60);
    CHECK(after.max_under_s > -2 * 60, "after alignment the estimate is at most 2 min low (%.1f min)", after.max_under_s / 60);
    CHECK(after.max_over_s < 3 * 60, "after alignment the estimate is at most 3 min high (%.1f min)", after.max_over_s / 60);
    CHECK(after.zero_while_remaining_s < 60, "no zero countdown with %.1f min left", after.zero_while_remaining_s / 60);
}

static void test_swap_split_around_change_commands()
{
    Synthetic g;
    for (int i = 0; i < 64; ++i) g.add_line(500);
    for (int i = 0; i < 24000; ++i) g.add_move(40, 0.05); // 20 min
    const unsigned before_swap = unsigned(g.line_bytes.size());
    g.add_swap(120.0);
    const unsigned swap_move = unsigned(g.line_bytes.size());
    for (int i = 0; i < 24000; ++i) g.add_move(40, 0.05); // 20 min
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    const auto a = plan.padding_lines.find(before_swap), b = plan.padding_lines.find(swap_move - 1);
    CHECK(a != plan.padding_lines.end() && b != plan.padding_lines.end(), "swap time must be padded before and after the change commands");
    // Firmware error while the swap runs: the file position sits at the end of the T line.
    std::vector<unsigned> ids;
    const auto padded = apply(g.line_bytes, plan, 128, ids);
    auto swap_errors = [&](const std::vector<size_t>& bytes, unsigned t_line) {
        size_t s = 0, at = 0;
        for (size_t i = 0; i < bytes.size(); ++i) { s += bytes[i]; if (i + 1 == t_line) at = s; }
        const double total = 24000 * 0.05 * 2 + 120.05, start = 24000 * 0.05, p = double(at) / double(s);
        double worst = 0;
        for (double f : { 0.0, 0.5, 1.0 }) {
            const double t = start + 120.0 * f, err = firmware_left_time(t, p) - (total - t);
            if (std::fabs(err) > std::fabs(worst)) worst = err;
        }
        return worst;
    };
    const unsigned t_line = before_swap + 1;
    const double unaligned = swap_errors(g.line_bytes, t_line), aligned = swap_errors(padded, ids[t_line]);
    // While the firmware blocks on the T line, p is frozen, so even ideal placement leaves +-(d/2)/p at the
    // swap's start and end. Here p is about 0.5: the floor is +-120 s. Allow 10 % plus the 30 s lead tolerance.
    CHECK(std::fabs(aligned) <= 1.1 * (0.5 * 120.0 / 0.5) + 30.0 && std::fabs(aligned) < std::fabs(unaligned),
          "error during a 120 s swap must stay near the (d/2)/p floor: %.0f s (unaligned %.0f s)", aligned, unaligned);
}

static void test_speed_factor_self_corrects()
{
    const Synthetic g = late_swaps_print();
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    std::vector<unsigned> ids;
    const auto padded = apply(g.line_bytes, plan, 128, ids);
    for (double factor : { 0.8, 1.25, 1.5 }) {
        const auto scaled = [factor](double d, size_t) { return d * factor; };
        const Errors e = evaluate(padded, remap(g.moves, ids), remap(g.exec_line, ids), g.tail, scaled, "scaled");
        const double total = [&] { double s = 0; for (const Move& m : g.moves) s += m.duration * factor; return s; }();
        CHECK(std::fabs(e.max_under_s) < 0.02 * total + 120 && e.max_over_s < 0.02 * total + 180,
              "speed factor %.2f: errors %.1f/%.1f min exceed tolerance", factor, e.max_under_s / 60, e.max_over_s / 60);
    }
}

static void test_unmodelled_delay_raises_estimate_without_hiding_it()
{
    // A swap that really takes 4 minutes more than estimated near the end. The estimate must be allowed
    // to rise (legitimate delay); it must not claim zero while the delay is still running.
    const Synthetic g = late_swaps_print();
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    std::vector<unsigned> ids;
    const auto padded = apply(g.line_bytes, plan, 128, ids);
    const size_t slow = g.moves.size() - 200;
    const auto delayed = [slow](double d, size_t i) { return i == slow ? d + 240.0 : d; };
    const Errors e = evaluate(padded, remap(g.moves, ids), remap(g.exec_line, ids), g.tail, delayed, "delayed");
    CHECK(e.zero_while_remaining_s < 60, "zero shown with %.1f min left", e.zero_while_remaining_s / 60);
    CHECK(e.max_under_s > -5 * 60, "underestimate bounded by the unmodelled delay (%.1f min)", e.max_under_s / 60);
}

static void test_growth_is_capped()
{
    // Extremely byte-sparse middle section: padding must stop at max_factor times the average rate.
    Synthetic g;
    for (int i = 0; i < 10000; ++i) g.add_move(200, 0.01);
    for (int i = 0; i < 100; ++i) g.add_move(20, 60.0);
    for (int i = 0; i < 10000; ++i) g.add_move(200, 0.01);
    const Params params;
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves, params);
    const double exec = double(g.ends().back());
    CHECK(plan.factor <= params.max_factor + 1e-9, "factor %.2f exceeds cap", plan.factor);
    CHECK(plan.added_bytes <= params.max_factor * exec + 1e6, "growth %.0f bytes too large", double(plan.added_bytes));
}

static void test_invalid_inputs()
{
    CHECK(!Slic3r::ProgressAlignment::plan({}, {}).valid(), "empty input must not plan");
    std::vector<size_t> ends{ 10, 20, 30 };
    std::vector<Move> moves{ { 2, NAN }, { 1, 1.0 } }; // NaN skipped, out-of-order skipped
    CHECK(!Slic3r::ProgressAlignment::plan(ends, moves).valid(), "degenerate input must not plan");
    CHECK(firmware_left_time(100, 0.0) == 0.0, "zero progress gives no estimate");
    CHECK(std::fabs(firmware_left_time(100, 0.25) - 300) < 1e-9, "firmware formula");
}

static void test_header_window_is_short()
{
    // The inherent early underestimate (header bytes read in no time) must be over within a few minutes.
    const Synthetic g = late_swaps_print();
    const Plan plan = Slic3r::ProgressAlignment::plan(g.ends(), g.moves);
    std::vector<unsigned> ids;
    const auto padded = apply(g.line_bytes, plan, 128, ids);
    const auto exec = remap(g.exec_line, ids);
    std::vector<size_t> ends; size_t s = 0; for (size_t b : padded) { s += b; ends.push_back(s); }
    double total = 0; for (const Move& m : g.moves) total += m.duration;
    double t = 0, settled_at = -1;
    for (size_t i = 0; i < g.moves.size(); ++i) {
        const double p = double(ends[exec[i] - 1]) / double(s + g.tail);
        const double err = firmware_left_time(t + g.moves[i].duration, p) - (total - t - g.moves[i].duration);
        if (settled_at < 0 && std::fabs(err) < 120) settled_at = t;
        if (settled_at >= 0 && t > settled_at + 60 && std::fabs(err) > 180) { settled_at = -1; }
        t += g.moves[i].duration;
    }
    CHECK(settled_at >= 0 && settled_at < 5 * 60, "estimate settles within 2 min of the truth by minute 5 (settled at %.1f min)", settled_at / 60);
}

int main()
{
    test_header_window_is_short();
    test_padding_line_format();
    test_uniform_file_needs_no_padding();
    test_late_swaps_countdown_no_longer_hits_zero();
    test_swap_split_around_change_commands();
    test_speed_factor_self_corrects();
    test_unmodelled_delay_raises_estimate_without_hiding_it();
    test_growth_is_capped();
    test_invalid_inputs();
    if (g_failures) { std::printf("%d failure(s)\n", g_failures); return 1; }
    std::printf("progress alignment: all tests passed\n");
    return 0;
}

main :: () {
    buffer_size := 1024 * 1024;
    buffer := NewArray(buffer_size, u8);
    defer array_free(buffer);

    seed := "The quick brown fox jumps over the lazy dog 2026-12-21 contact test@example.com or visit https:\x2f\x2fpulsar.dev/docs/api/v1 OPTIONS /health\n";
    cursor := 0;
    while cursor < buffer_size {
        copy_count := min(seed.count, buffer_size - cursor);
        memcpy(buffer.data + cursor, seed.data, copy_count);
        cursor += copy_count;
    }

    needle_literal := "FINAL_TARGET_TOKEN";
    needle_method := "DELETE /resource/99";
    memcpy(buffer.data + buffer_size - 64, needle_literal.data, needle_literal.count);
    memcpy(buffer.data + buffer_size - 32, needle_method.data, needle_method.count);

    haystack := string.{ data = buffer.data, count = buffer.count };

    benchmark_pattern("exact literal (SIMD)", "FINAL_TARGET_TOKEN", haystack, 50, false);
    benchmark_pattern("literal alternation (Teddy)", "GET|POST|PUT|DELETE|PATCH", haystack, 50, false);
    benchmark_pattern("prefix + Lazy DFA (URL)", "https:\x2f\x2f[a-zA-Z0-9./_-]+", haystack, 20, false);
    benchmark_pattern("inner literal + Lazy DFA (email)", "[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}", haystack, 10, false);
    benchmark_pattern("date captures (One-Pass DFA)", "(\\d{4})-(\\d{2})-(\\d{2})", haystack, 20, true);

    redos_buffer := NewArray(501, u8);
    defer array_free(redos_buffer);
    memset(redos_buffer.data, #char "a", 500);
    redos_buffer[500] = #char "c";
    redos_input := string.{ data = redos_buffer.data, count = redos_buffer.count };

    redos_regexp, redos_error := RegExp.compile("(a+)+b");
    defer RegExp.deinit(*redos_regexp);
    assert(redos_error.code == .NONE);
    redos_start := seconds_since_init();
    redos_matched := RegExp.is_match(*redos_regexp, redos_input);
    redos_milliseconds := (seconds_since_init() - redos_start) * 1000.0;
    print("ReDoS (a+)+b on 500 a's + c: matched=%, elapsed=% ms\n", redos_matched, formatFloat(redos_milliseconds, trailing_width = 4, zero_removal = .NO));
}

#scope_file

benchmark_pattern :: (label: string, pattern: string, input: string, iterations: int, with_captures: bool) {
    regexp, error := RegExp.compile(pattern);
    defer RegExp.deinit(*regexp);
    assert(error.code == .NONE, "Failed to compile: %", pattern);

    matcher: RegExp.RegExp_Matcher;
    RegExp.init(*matcher, *regexp);
    defer RegExp.deinit(*matcher);

    captures := NewArray(regexp.capture_count + 1, RegExp.RegExp_Span);
    defer array_free(captures);

    total_matches := 0;
    start_time := seconds_since_init();
    for 0..iterations-1 {
        if with_captures {
            if RegExp.match(*matcher, input, captures, 0, false) total_matches += 1;
        } else {
            found, _ := RegExp.find(*matcher, input, 0, false);
            if found total_matches += 1;
        }
    }
    elapsed := seconds_since_init() - start_time;
    total_megabytes := cast(float64) (input.count * iterations) / (1024.0 * 1024.0);
    throughput := ifx elapsed > 0.0 then total_megabytes / elapsed else 0.0;
    print("%: matches=%, elapsed=% ms, throughput=% MB/s\n",
        label,
        total_matches,
        formatFloat(elapsed * 1000.0, trailing_width = 2, zero_removal = .NO),
        formatFloat(throughput, trailing_width = 1, zero_removal = .NO));
}

#import "Basic";
RegExp :: #import,dir "..";

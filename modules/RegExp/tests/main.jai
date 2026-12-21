main :: () {
    defer report_memory_leaks();

    run_literal_and_prefilter_tests();
    run_quantifier_tests();
    run_anchor_and_flag_tests();
    run_character_class_and_unicode_tests();
    run_capture_and_group_tests();
    run_backreference_tests();
    run_lookaround_tests();
    run_redos_and_nullable_tests();
    run_syntax_error_tests();
    run_matcher_reuse_and_find_all_tests();

    if failed_count > 0 {
        print("\nRegExp tests failed: % failed, % passed\n", failed_count, passed_count);
        exit(1);
    }

    print("\nAll RegExp tests passed! (%/%)\n", passed_count, passed_count);
}

#scope_file

check :: (condition: bool, label: string, location := #caller_location) {
    if condition {
        passed_count += 1;
    } else {
        failed_count += 1;
        log_error("[ FAIL ] % (%:%)", label, location.fully_pathed_filename, location.line_number);
    }
}

span_text :: (input: string, span: RegExp.RegExp_Span) -> string {
    if !span.matched return "";
    return slice(input, span.start, span.end - span.start);
}

run_literal_and_prefilter_tests :: () {
    {
        regexp, error := RegExp.compile("hello");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile exact literal");
        check(RegExp.is_match(*regexp, "say hello world"), "is_match exact literal hit");
        check(!RegExp.is_match(*regexp, "say hi world"), "is_match exact literal miss");
        found, span := RegExp.find(*regexp, "say hello world");
        check(found && span.start == 4 && span.end == 9, "find exact literal span");
    }

    {
        regexp, error := RegExp.compile("GET|POST|PUT|DELETE|PATCH");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile literal alternation");
        check(regexp.prefilter.kind == .EXACT_LITERAL_SET, "teddy prefilter selected");
        found, span := RegExp.find(*regexp, "xxxxxxxxxxxxxxxDELETE /api/v1 HTTP/1.1");
        check(found && span_text("xxxxxxxxxxxxxxxDELETE /api/v1 HTTP/1.1", span) == "DELETE", "teddy match DELETE");
        check(!RegExp.is_match(*regexp, "OPTIONS /api/v1 HTTP/1.1"), "teddy miss OPTIONS");
    }

    {
        large_buffer := NewArray(120000, u8);
        defer array_free(large_buffer);
        memset(large_buffer.data, #char " ", large_buffer.count);
        target := "needle_value";
        memcpy(large_buffer.data + 110000, target.data, target.count);
        large_string := string.{ data = large_buffer.data, count = large_buffer.count };

        regexp, error := RegExp.compile("needle_[a-z]+");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile prefix literal regex");
        found, span := RegExp.find(*regexp, large_string);
        check(found && span.start == 110000 && span.end == 110012, "find in 120KB buffer");
    }

    {
        regexp, error := RegExp.compile("[a-z]+@example\\.com");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile inner literal regex");
        check(regexp.prefilter.kind == .INNER_LITERAL, "inner literal prefilter selected");
        found, span := RegExp.find(*regexp, "contact: alice@example.com today");
        check(found && span_text("contact: alice@example.com today", span) == "alice@example.com", "inner literal match");
    }

    {
        regexp, error := RegExp.compile("a|ab");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile priority alternation");
        found, span := RegExp.find(*regexp, "ab");
        check(found && span_text("ab", span) == "a", "leftmost-first alternation priority");
    }
}

run_quantifier_tests :: () {
    {
        regexp, error := RegExp.compile("a+b*c?d{2,4}");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile quantifiers");
        check(RegExp.is_match(*regexp, "aaabbcddd"), "match quantifiers full");
        check(RegExp.is_match(*regexp, "add"), "match quantifiers minimum");
        check(!RegExp.is_match(*regexp, "ad"), "reject below minimum");
    }

    {
        regexp, error := RegExp.compile("<.*?>");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile lazy star");
        input := "<b>bold</b>";
        found, span := RegExp.find(*regexp, input);
        check(found && span_text(input, span) == "<b>", "lazy star stops early");
    }

    {
        regexp, error := RegExp.compile("<.*>");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile greedy star");
        input := "<b>bold</b>";
        found, span := RegExp.find(*regexp, input);
        check(found && span_text(input, span) == "<b>bold</b>", "greedy star consumes all");
    }

    {
        regexp, error := RegExp.compile("a{2,4}?");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile lazy braced quantifier");
        found, span := RegExp.find(*regexp, "aaaa");
        check(found && span.start == 0 && span.end == 2, "lazy braced matches minimum");
    }
}

run_anchor_and_flag_tests :: () {
    {
        regexp, error := RegExp.compile("^hello$");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile line anchors");
        check(RegExp.is_match(*regexp, "hello"), "match full anchored");
        check(!RegExp.is_match(*regexp, "a\nhello\nb"), "singleline rejects multiline");
    }

    {
        regexp, error := RegExp.compile("^hello$", .MULTILINE);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile multiline anchors");
        found, span := RegExp.find(*regexp, "first\nhello\nlast");
        check(found && span.start == 6 && span.end == 11, "multiline matches inner line");
    }

    {
        regexp_normal, _ := RegExp.compile("a.b");
        defer RegExp.deinit(*regexp_normal);
        check(!RegExp.is_match(*regexp_normal, "a\nb"), "dot does not match newline by default");

        regexp_dot_all, _ := RegExp.compile("a.b", .DOT_ALL);
        defer RegExp.deinit(*regexp_dot_all);
        check(RegExp.is_match(*regexp_dot_all, "a\nb"), "dotAll matches newline");
    }

    {
        regexp, _ := RegExp.compile("\\bword\\b");
        defer RegExp.deinit(*regexp);
        check(RegExp.is_match(*regexp, "a word here"), "word boundary hit");
        check(!RegExp.is_match(*regexp, "awordhere"), "word boundary miss");
    }

    {
        regexp, _ := RegExp.compile("foo", .STICKY);
        defer RegExp.deinit(*regexp);
        check(!RegExp.is_match(*regexp, "barfoo", 0), "sticky rejects non-start");
        check(RegExp.is_match(*regexp, "barfoo", 3), "sticky matches at start_index");
    }

    {
        regexp, _ := RegExp.compile("café", .IGNORE_CASE | .UNICODE);
        defer RegExp.deinit(*regexp);
        check(RegExp.is_match(*regexp, "CAFÉ"), "unicode ignoreCase match");
    }
}

run_character_class_and_unicode_tests :: () {
    {
        regexp, error := RegExp.compile("[\\b]+");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile backspace in class");
        check(RegExp.is_match(*regexp, "\x08"), "match backspace in class");
    }

    {
        regexp, error := RegExp.compile("\\s+");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile whitespace class");
        check(RegExp.is_match(*regexp, "\x0B"), "whitespace includes vertical tab");
        check(RegExp.is_match(*regexp, "\u00A0"), "whitespace includes nbsp");
        check(RegExp.is_match(*regexp, "\uFEFF"), "whitespace includes bom");
        check(RegExp.is_match(*regexp, "\u2028"), "whitespace includes line separator");
    }

    {
        regexp, error := RegExp.compile("\\p{L}+", .UNICODE);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile unicode letter property");
        found, span := RegExp.find(*regexp, "123Ångström456");
        check(found && span_text("123Ångström456", span) == "Ångström", "unicode letter property match");
    }

    {
        regexp, error := RegExp.compile("\\p{ASCII_Hex_Digit}+", .UNICODE);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile ascii hex digit property");
        found, span := RegExp.find(*regexp, "zzDEADbeefGG");
        check(found && span_text("zzDEADbeefGG", span) == "DEADbeef", "ascii hex digit match");
    }

    {
        regexp, error := RegExp.compile("[^0-9]+");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile negated class");
        found, span := RegExp.find(*regexp, "123abc456");
        check(found && span_text("123abc456", span) == "abc", "negated class match");
    }
}

run_capture_and_group_tests :: () {
    {
        regexp, error := RegExp.compile("(\\d{4})-(\\d{2})-(\\d{2})");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile date capture regex");
        check((regexp.capabilities & .CAN_USE_ONE_PASS) != 0, "date capture uses one-pass automaton");
        captures: [4] RegExp.RegExp_Span;
        input := "date=2026-12-21!";
        matched := RegExp.match(*regexp, input, captures);
        check(matched, "date capture matched");
        check(span_text(input, captures[0]) == "2026-12-21", "date capture 0");
        check(span_text(input, captures[1]) == "2026", "date capture 1");
        check(span_text(input, captures[2]) == "12", "date capture 2");
        check(span_text(input, captures[3]) == "21", "date capture 3");
    }

    {
        regexp, error := RegExp.compile("(?<year>\\d{4})-(?<month>\\d{2})");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile named captures");
        found_year, year_index := RegExp.find_named_capture(*regexp, "year");
        found_month, month_index := RegExp.find_named_capture(*regexp, "month");
        check(found_year && year_index == 1 && found_month && month_index == 2, "named capture indices");
        captures: [3] RegExp.RegExp_Span;
        input := "2026-12";
        check(RegExp.match(*regexp, input, captures) && span_text(input, captures[year_index]) == "2026", "named capture value");
    }

    {
        regexp, error := RegExp.compile("(?<value>a)|(?<value>b)");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "duplicate named captures in separate branches allowed");
    }

    {
        regexp, error := RegExp.compile("((a)?b)+", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile repeated optional capture");
        captures: [3] RegExp.RegExp_Span;
        input := "abb";
        matched := RegExp.match(*regexp, input, captures);
        check(matched && captures[1].matched && !captures[2].matched, "inner optional capture cleared on empty iteration");
    }

    {
        regexp, error := RegExp.compile("(?i:abc)def");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile modifier group");
        check(RegExp.is_match(*regexp, "ABCdef"), "modifier group enables ignoreCase inside");
        check(!RegExp.is_match(*regexp, "ABCDEF"), "modifier group scopes ignoreCase");
    }
}

run_backreference_tests :: () {
    {
        regexp, error := RegExp.compile("(\\w+)\\s+\\1", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile backreference");
        check(RegExp.is_match(*regexp, "hello hello"), "backreference hit");
        check(!RegExp.is_match(*regexp, "hello world"), "backreference miss");
    }

    {
        regexp, error := RegExp.compile("(?<word>\\w+)\\s+\\k<word>", .IGNORE_CASE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile named case-insensitive backreference");
        check(RegExp.is_match(*regexp, "Hello hello"), "named case-insensitive backreference hit");
        check(!RegExp.is_match(*regexp, "Hello world"), "named case-insensitive backreference miss");
    }
}

run_lookaround_tests :: () {
    {
        regexp, error := RegExp.compile("foo(?=bar)", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile positive lookahead");
        found, span := RegExp.find(*regexp, "foobaz foobar");
        check(found && span.start == 7 && span.end == 10, "positive lookahead match");
    }

    {
        regexp, error := RegExp.compile("foo(?!bar)", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile negative lookahead");
        found, span := RegExp.find(*regexp, "foobar foobaz");
        check(found && span.start == 7 && span.end == 10, "negative lookahead match");
    }

    {
        regexp, error := RegExp.compile("(?<=foo)bar", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile positive lookbehind");
        found, span := RegExp.find(*regexp, "bazbar foobar");
        check(found && span.start == 10 && span.end == 13, "positive lookbehind match");
    }

    {
        regexp, error := RegExp.compile("(?<!foo)bar", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile negative lookbehind");
        found, span := RegExp.find(*regexp, "foobar bazbar");
        check(found && span.start == 10 && span.end == 13, "negative lookbehind match");
    }

    {
        regexp, error := RegExp.compile("(?<=a+b)c", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile variable-length lookbehind");
        check(RegExp.is_match(*regexp, "aaabc"), "variable-length lookbehind hit");
        check(!RegExp.is_match(*regexp, "bc"), "variable-length lookbehind miss");
    }
}

run_redos_and_nullable_tests :: () {
    {
        regexp, error := RegExp.compile("(a+)+b");
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile redos pattern");
        buffer := NewArray(120, u8);
        defer array_free(buffer);
        memset(buffer.data, #char "a", 119);
        buffer[119] = #char "c";
        input := string.{ data = buffer.data, count = buffer.count };

        start_time := seconds_since_init();
        matched := RegExp.is_match(*regexp, input);
        elapsed_milliseconds := (seconds_since_init() - start_time) * 1000.0;
        check(!matched, "redos pattern returns false");
        check(elapsed_milliseconds < 50.0, "redos pattern finishes in linear time");
    }

    {
        regexp, error := RegExp.compile("(?:a*)*", .NONE, .ECMASCRIPT);
        defer RegExp.deinit(*regexp);
        check(error.code == .NONE, "compile nullable star");
        check(RegExp.is_match(*regexp, "aaa"), "nullable star terminates");
    }
}

run_syntax_error_tests :: () {
    {
        _, error := RegExp.compile("(unclosed");
        check(error.code != .NONE, "reject unclosed group");
    }
    {
        _, error := RegExp.compile("[unclosed");
        check(error.code != .NONE, "reject unclosed class");
    }
    {
        _, error := RegExp.compile("a{3,1}");
        check(error.code != .NONE, "reject inverted quantifier");
    }
    {
        _, error := RegExp.compile("*abc");
        check(error.code != .NONE, "reject nothing to repeat");
    }
    {
        _, error := RegExp.compile("(?<duplicate>a)(?<duplicate>b)");
        check(error.code != .NONE, "reject duplicate named capture in same branch");
    }
    {
        _, error := RegExp.compile("(?-:a)");
        check(error.code != .NONE, "reject empty modifier group");
    }
}

run_matcher_reuse_and_find_all_tests :: () {
    regexp, error := RegExp.compile("\\d+");
    defer RegExp.deinit(*regexp);
    check(error.code == .NONE, "compile digits for find_all");

    matcher: RegExp.RegExp_Matcher;
    RegExp.init(*matcher, *regexp);
    defer RegExp.deinit(*matcher);

    for 0..50 {
        check(RegExp.is_match(*matcher, "item 42"), "reused matcher hit");
        check(!RegExp.is_match(*matcher, "no digits here"), "reused matcher miss");
    }

    input := "a1 b22 c333 d4444";
    results := RegExp.find_all(*matcher, input);
    defer array_free(results);
    check(results.count == 4, "find_all count");
    check(span_text(input, results[0]) == "1", "find_all 0");
    check(span_text(input, results[1]) == "22", "find_all 1");
    check(span_text(input, results[2]) == "333", "find_all 2");
    check(span_text(input, results[3]) == "4444", "find_all 3");
}

passed_count := 0;
failed_count := 0;

#import "Basic" () (MEMORY_DEBUGGER = true, TEMP_ALLOCATOR_OVERWRITE_MEMORY = false);
#import "String";
RegExp :: #import,dir "..";

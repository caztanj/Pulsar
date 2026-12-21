test_regexp :: () {
    test("basic literal test hit", () => {
        code := #string JS
            let expression = new RegExp('foo');
            let matched = expression.test('foobar');
        JS;

        run_test(code);
        expect_global("matched", .BOOLEAN, true);
    });

    test("basic literal test miss", () => {
        code := #string JS
            let expression = new RegExp('bar');
            let matched = expression.test('foo');
        JS;

        run_test(code);
        expect_global("matched", .BOOLEAN, false);
    });

    test("exec basic match", () => {
        code := #string JS
            let expression = new RegExp('hello');
            let result = expression.exec('hello world');
            let matched = result !== null && result[0] === 'hello' && result.index === 0;
        JS;

        run_test(code);
        expect_global("matched", .BOOLEAN, true);
    });

    test("exec captures and unmatched optional", () => {
        code := #string JS
            let expression = new RegExp('o(o)(z)?');
            let result = expression.exec('foobar');
            let matched = result !== null && result[0] === 'oo' && result[1] === 'o' && result[2] === undefined;
        JS;

        run_test(code);
        expect_global("matched", .BOOLEAN, true);
    });

    test("named captures", () => {
        code := #string JS
            let expression = new RegExp('(?<year>\\d{4})-(?<month>\\d{2})');
            let result = expression.exec('date 2026-12');
            let year = result.groups.year;
            let month = result.groups.month;
        JS;

        run_test(code);
        expect_global("year", .STRING, "2026");
        expect_global("month", .STRING, "12");
    });

    test("flags ignoreCase multiline dotAll global sticky", () => {
        code := #string JS
            let ignoreCaseMatched = new RegExp('hello', 'i').test('HELLO');
            let multilineMatched = new RegExp('^world$', 'm').test('hello\nworld\nend');
            let dotAllMatched = new RegExp('a.b', 's').test('a\nb');
            let globalExpression = new RegExp('ab', 'g');
            let firstHit = globalExpression.test('ab ab');
            let secondIndex = globalExpression.lastIndex;
            let secondHit = globalExpression.test('ab ab');
            let thirdHit = globalExpression.test('ab ab');
            let stickyExpression = new RegExp('foo', 'y');
            let stickyMiss = stickyExpression.test('barfoo');
            stickyExpression.lastIndex = 3;
            let stickyHit = stickyExpression.test('barfoo');
        JS;

        run_test(code);
        expect_global("ignoreCaseMatched", .BOOLEAN, true);
        expect_global("multilineMatched", .BOOLEAN, true);
        expect_global("dotAllMatched", .BOOLEAN, true);
        expect_global("firstHit", .BOOLEAN, true);
        expect_global("secondIndex", .NUMBER, 2.0);
        expect_global("secondHit", .BOOLEAN, true);
        expect_global("thirdHit", .BOOLEAN, false);
        expect_global("stickyMiss", .BOOLEAN, false);
        expect_global("stickyHit", .BOOLEAN, true);
    });

    test("lookahead lookbehind and backreferences", () => {
        code := #string JS
            let lookaheadHit = new RegExp('foo(?=bar)').test('foobar');
            let lookaheadMiss = new RegExp('foo(?!bar)').test('foobar');
            let lookbehindHit = new RegExp('(?<=foo)bar').test('foobar');
            let lookbehindMiss = new RegExp('(?<!foo)bar').test('foobar');
            let backreferenceHit = new RegExp('(\\w+)\\s+\\1').test('echo echo');
            let backreferenceMiss = new RegExp('(\\w+)\\s+\\1').test('echo world');
        JS;

        run_test(code);
        expect_global("lookaheadHit", .BOOLEAN, true);
        expect_global("lookaheadMiss", .BOOLEAN, false);
        expect_global("lookbehindHit", .BOOLEAN, true);
        expect_global("lookbehindMiss", .BOOLEAN, false);
        expect_global("backreferenceHit", .BOOLEAN, true);
        expect_global("backreferenceMiss", .BOOLEAN, false);
    });

    test("string replace with regexp", () => {
        code := #string JS
            let replaced = 'a1 b2 c3'.replace(new RegExp('\\d+', 'g'), 'X');
            let callbackReplaced = 'a1 b2'.replace(new RegExp('\\d+', 'g'), (match) => {
                return '[' + match + ']';
            });
        JS;

        run_test(code);
        expect_global("replaced", .STRING, "aX bX cX");
        expect_global("callbackReplaced", .STRING, "a[1] b[2]");
    });

    test("linear time redos protection", () => {
        code := #string JS
            let input = 'a'.repeat(100) + 'c';
            let matched = new RegExp('(a+)+b').test(input);
        JS;

        run_test(code);
        expect_global("matched", .BOOLEAN, false);
    });
}

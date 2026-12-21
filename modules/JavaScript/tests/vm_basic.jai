test_vm_basic :: () {
    test(() => {
        code := #string JS
            let x = 10;
            let y = 20;
            let z = x + y;
        JS;

        run_test(code);
        expect_global("x", .NUMBER, 10.0);
        expect_global("y", .NUMBER, 20.0);
        expect_global("z", .NUMBER, 30.0);
    });

    test(() => {
        code := #string JS
            let a = [10, 20, 30];
            let b = a[1];
        JS;

        run_test(code);
        expect_global("a", .ARRAY, null);
        a := get_global(context.vm, "a");
        expect_array_count(a, 3);
        expect_global("b", .NUMBER, 20.0);
    });

    test(() => {
        code := #string JS
            let o = {x: 10, y: 20};
            let z = o.x + o.y;
        JS;

        run_test(code);
        expect_global("o", .OBJECT, null);
        expect_global("z", .NUMBER, 30.0);
    });

    test(() => {
        code := #string JS
            let a = [1, 2, 3, 4];
            let b = a.length;
            let s = 'hello';
            let c = s.length;
            let d = [].length;
            let e = ''.length;
        JS;

        run_test(code);
        expect_global("b", .NUMBER, 4.0);
        expect_global("c", .NUMBER, 5.0);
        expect_global("d", .NUMBER, 0.0);
        expect_global("e", .NUMBER, 0.0);
    });

    test("directive prologue in Function constructor ignores middle use strict", () => {
        code := #string JS
            var functionObject = new Function("parameter", "eval('publicValue = 1;'); 'use strict'; anotherVariable = 2;");
            functionObject();
        JS;

        run_test(code);
        expect_global("publicValue", .NUMBER, 1.0);
        expect_global("anotherVariable", .NUMBER, 2.0);
    });

    test("undeclared global assignment throws ReferenceError only in strict mode", () => {
        code := #string JS
            var strictThrew = false;
            function strictFunction() {
                "use strict";
                undeclaredStrictTarget = 1;
            }
            try {
                strictFunction();
            } catch (error) {
                strictThrew = error instanceof ReferenceError;
            }
            function nonStrictFunction() {
                undeclaredNonStrictTarget = 42;
            }
            nonStrictFunction();
        JS;

        run_test(code);
        expect_global("strictThrew", .BOOLEAN, true);
        expect_global("undeclaredNonStrictTarget", .NUMBER, 42.0);
    });

    test("non-directive strings do not enable strict mode while later directives do", () => {
        code := #string JS
            function afterEmptyStatement() {
                ; 'use strict';
                return this !== undefined;
            }
            function withEscapeSequence() {
                'use\u0020strict';
                return this !== undefined;
            }
            function parenthesizedDirective() {
                ('use strict');
                return this !== undefined;
            }
            function afterOtherDirective() {
                "other directive";
                "use strict";
                return this === undefined;
            }
            var emptyResult = afterEmptyStatement.call(undefined);
            var escapeResult = withEscapeSequence.call(undefined);
            var parenthesizedResult = parenthesizedDirective.call(undefined);
            var secondDirectiveResult = afterOtherDirective.call(undefined);
        JS;

        run_test(code);
        expect_global("emptyResult", .BOOLEAN, true);
        expect_global("escapeResult", .BOOLEAN, true);
        expect_global("parenthesizedResult", .BOOLEAN, true);
        expect_global("secondDirectiveResult", .BOOLEAN, true);
    });
}

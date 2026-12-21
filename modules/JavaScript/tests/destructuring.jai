test_destructuring :: () {
    test(() => {
        code := #string JS
            let a;
            let b;
            [a, b] = [1, 2];
        JS;

        run_test(code);
        expect_global("a", .NUMBER, 1);
        expect_global("b", .NUMBER, 2);
    });

    test(() => {
        code := #string JS
            let [a, b] = [100, 200];
        JS;

        run_test(code);
        expect_global("a", .NUMBER, 100);
        expect_global("b", .NUMBER, 200);
    });

    test(() => {
        code := #string JS
            let { x, y } = { x: 300, y: 400 };
        JS;

        run_test(code);
        expect_global("x", .NUMBER, 300);
        expect_global("y", .NUMBER, 400);
    });

    test(() => {
        code := #string JS
            let { a: x, b: y } = { a: 10, b: 20 };
        JS;

        run_test(code);
        expect_global("x", .NUMBER, 10);
        expect_global("y", .NUMBER, 20);
    });

    test(() => {
        code := #string JS
            let [a, [b, c]] = [1, [2, 3]];
        JS;

        run_test(code);
        expect_global("a", .NUMBER, 1);
        expect_global("b", .NUMBER, 2);
        expect_global("c", .NUMBER, 3);
    });

    test(() => {
        code := #string JS
            let arr = [[1, 2]];
            let a;
            let b;
            for ([a, b] of arr) {}
        JS;

        run_test(code);
        expect_global("a", .NUMBER, 1);
        expect_global("b", .NUMBER, 2);
    });

    test("with statement dynamic binding order in computed destructuring", () => {
        code := #string JS
            var log = [];
            var sourceKey = {
                toString: () => {
                    log.push("sourceKey");
                    return "p";
                }
            };
            var source = {
                get p() {
                    log.push("get source");
                    return undefined;
                }
            };
            var environmentProxy = new Proxy({}, {
                has(target, propertyKey) {
                    log.push("binding::" + propertyKey);
                    return false;
                }
            });
            var defaultValue = 0;
            var variableTarget;

            with (environmentProxy) {
                var {
                    [sourceKey]: variableTarget = defaultValue
                } = source;
            }

            var joinedLog = log.join(",");

            var targetObject = { existing: 10 };
            var readValue = 0;
            with (targetObject) {
                readValue = existing;
                existing = 42;
            }
            var updatedValue = targetObject.existing;
        JS;

        run_test(code);
        expect_global("joinedLog", .STRING, "binding::source,binding::sourceKey,sourceKey,binding::variableTarget,get source,binding::defaultValue");
        expect_global("variableTarget", .NUMBER, 0.0);
        expect_global("readValue", .NUMBER, 10.0);
        expect_global("updatedValue", .NUMBER, 42.0);
    });
}

test_object :: () {
    test(() => {
        code := #string JS
            let proto = { x: 10, y: 20 };
            let obj = { y: 30 };
            Object.setPrototypeOf(obj, proto);
            let a = obj.x;
            let b = obj.y;
            let c = obj.z;
        JS;

        run_test(code);
        expect_global("a", .NUMBER, 10.0);
        expect_global("b", .NUMBER, 30.0);
        expect_global("c", .UNDEFINED, null);
    });

    test(() => {
        code := #string JS
            let proto = { a: 1 };
            let obj = Object.create(proto);
            let p = Object.getPrototypeOf(obj);
            let valB = 0;
            Object.defineProperty(obj, 'b', { value: 2 });
            valB = obj.b;
            let desc = Object.getOwnPropertyDescriptor(obj, 'b');
        JS;

        run_test(code);
        expect_global("valB", .NUMBER, 2.0);
        
        object_value := get_global(context.vm, "obj");
        prototype_property_value := get_global(context.vm, "p");
        prototype_value := get_global(context.vm, "proto");
        descriptor_value := get_global(context.vm, "desc");

        expect_type(object_value, .OBJECT);
        expect_equals(object_value.object.prototype, prototype_value.object);
        expect_equals(prototype_property_value.object, prototype_value.object);
        expect_type(descriptor_value, .OBJECT);

        expect_global_property("desc", .OBJECT, "value", .NUMBER, 2.0);
    });

    test("strict delete on non-configurable mapped arguments throws TypeError", () => {
        code := #string JS
            var threwTypeError = false;
            var sloppyDeleteResult = true;
            var parameterAfter = 0;
            var argumentAfter = 0;
            var mappedAfterUpdate = 0;

            function verifyStrictDelete(firstParameter) {
                Object.defineProperty(arguments, "0", { configurable: false });
                var savedArguments = arguments;
                try {
                    (function() { "use strict"; delete savedArguments[0]; })();
                } catch (error) {
                    threwTypeError = error instanceof TypeError;
                }
                sloppyDeleteResult = delete savedArguments[0];
                parameterAfter = firstParameter;
                argumentAfter = arguments[0];
                firstParameter = 2;
                mappedAfterUpdate = arguments[0];
            }

            verifyStrictDelete(1);
        JS;

        run_test(code);
        expect_global("threwTypeError", .BOOLEAN, true);
        expect_global("sloppyDeleteResult", .BOOLEAN, false);
        expect_global("parameterAfter", .NUMBER, 1.0);
        expect_global("argumentAfter", .NUMBER, 1.0);
        expect_global("mappedAfterUpdate", .NUMBER, 2.0);
    });

    test("super resolves via home object on object literals and classes", () => {
        code := #string JS
            function identity(value) {
                return value;
            }

            var written = "";
            var prototypeObject = {
                describe() {
                    return " proto";
                },
                record(label, value) {
                    written = label + " " + value;
                }
            };

            var targetObject = {
                get ['a']() { return 'a' + super.describe(); },
                get [identity('b')]() { return 'b' + super.describe(); },
                get [0]() { return '0' + super.describe(); },
                get [identity(1)]() { return '1' + super.describe(); },
                set ['x'](value) { super.record('x', value); },
                callDescribe() { return 'method' + super.describe(); }
            };

            Object.setPrototypeOf(targetObject, prototypeObject);
            var childObject = Object.create(targetObject);

            var getterA = targetObject.a;
            var getterB = targetObject.b;
            var getter0 = targetObject[0];
            var getter1 = targetObject[1];
            var childGetterA = childObject.a;
            var methodResult = targetObject.callDescribe();
            targetObject.x = 7;

            class Base {
                label() { return "base"; }
                static staticLabel() { return "static-base"; }
            }

            class Derived extends Base {
                label() { return super.label() + "-derived"; }
                static staticLabel() { return super.staticLabel() + "-derived"; }
            }

            var instanceLabel = new Derived().label();
            var classLabel = Derived.staticLabel();
        JS;

        run_test(code);
        expect_global("getterA", .STRING, "a proto");
        expect_global("getterB", .STRING, "b proto");
        expect_global("getter0", .STRING, "0 proto");
        expect_global("getter1", .STRING, "1 proto");
        expect_global("childGetterA", .STRING, "a proto");
        expect_global("methodResult", .STRING, "method proto");
        expect_global("written", .STRING, "x 7");
        expect_global("instanceLabel", .STRING, "base-derived");
        expect_global("classLabel", .STRING, "static-base-derived");
    });
}

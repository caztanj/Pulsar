test_typed_array :: () {
    test(() => {
        code := #string JS
            let arr = new Uint8Array(5);
            let len = arr.length;

            arr[0] = 10;
            arr[4] = 20;

            let first = arr[0];
            let last = arr[4];
            let middle = arr[2];

            let isInstance = arr instanceof Uint8Array;

            let arr2 = new Uint8Array([1, 2, 3, 4, 5]);
            let arr3 = new Uint8Array(arr2);
            let arr3_1 = arr3[1];

            arr3.set([10, 20], 1);
            let arr3_str = arr3.join("-");

            let sliced = arr3.slice(1, 3);
            let sliced_str = sliced.join(",");

            arr3.fill(99, 1, 3);
            let fill_str = arr3.join("-");

            let index = arr3.indexOf(99);
            let has99 = arr3.includes(99);

            arr3.reverse();
            let rev_str = arr3.join("-");

            let mapped = arr3.map(x => x * 2);
            let map_str = mapped.join("-");

            let filtered = mapped.filter(x => x > 100);
            let filt_str = filtered.join("-");

            let sum = filtered.reduce((acc, curr) => acc + curr, 0);

            let forEachSum = 0;
            filtered.forEach(x => forEachSum += x);

            // Test clamping in Uint8ClampedArray
            let clamped = new Uint8ClampedArray(3);
            clamped[0] = -50;
            clamped[1] = 150;
            clamped[2] = 500;
            let clamped_str = clamped.join(",");

            // Test precision in Float64Array
            let floatArr = new Float64Array(2);
            floatArr[0] = 3.14159;
            floatArr[1] = -2.718;
            let float_str = floatArr.join(",");

            // Test precision in Int32Array
            let int32Arr = new Int32Array(2);
            int32Arr[0] = -123456789;
            int32Arr[1] = 987654321;
            let int32_str = int32Arr.join(",");

            // Test wrapping / overflow in Int8Array
            let int8Arr = new Int8Array(1);
            int8Arr[0] = 128; // overflows to -128 in C/C++ but let's see. Wait, in our implementation we just cast(s8) val. 128 as s8 is -128.
            let int8_val = int8Arr[0];

            // Test resizable buffer with for-of iteration
            let rab = new ArrayBuffer(10, { maxByteLength: 20 });
            let ta = new Uint8Array(rab);
            for (let i = 0; i < 10; i++) ta[i] = i;
            let rab_values = [];
            let rab_resized = false;
            for (let value of ta) {
                rab_values.push(value);
                if (!rab_resized && rab_values.length == 10) {
                    rab.resize(20);
                    rab_resized = true;
                }
            }
            let rab_total_values = rab_values.length;
            let rab_byte_length = rab.byteLength;

            function subClass(type) {
                try {
                    return new Function('return class My' + type + ' extends ' + type + ' {}')();
                } catch (e) {}
            }
            const MyUint8Array = subClass('Uint8Array');
            let has_subclass = typeof MyUint8Array === 'function';

            let rab2 = new ArrayBuffer(10, { maxByteLength: 20 });
            let sub_ta = new MyUint8Array(rab2);
            for (let i = 0; i < 10; i++) sub_ta[i] = i * 2;
            let sub_values = [];
            for (let v of sub_ta) sub_values.push(v);
            let sub_values_count = sub_values.length;
            let sub_first = sub_values[0];
            let sub_last = sub_values[9];
        JS;

        run_test(code);
        expect_global("len", .NUMBER, 5.0);
        expect_global("first", .NUMBER, 10.0);
        expect_global("last", .NUMBER, 20.0);
        expect_global("middle", .NUMBER, 0.0);
        expect_global("isInstance", .BOOLEAN, true);

        expect_global("arr3_1", .NUMBER, 2.0);
        expect_global("arr3_str", .STRING, "1-10-20-4-5");
        expect_global("sliced_str", .STRING, "10,20");
        expect_global("fill_str", .STRING, "1-99-99-4-5");
        expect_global("index", .NUMBER, 1.0);
        expect_global("has99", .BOOLEAN, true);
        expect_global("rev_str", .STRING, "5-4-99-99-1");
        expect_global("map_str", .STRING, "10-8-198-198-2");
        expect_global("filt_str", .STRING, "198-198");
        expect_global("sum", .NUMBER, 396.0);
        expect_global("forEachSum", .NUMBER, 396.0);

        expect_global("clamped_str", .STRING, "0,150,255");
        expect_global("float_str", .STRING, "3.14159,-2.718");
        expect_global("int32_str", .STRING, "-123456789,987654321");
        expect_global("int8_val", .NUMBER, -128.0);

        expect_global("rab_total_values", .NUMBER, 20.0);
        expect_global("rab_byte_length", .NUMBER, 20.0);
        expect_global("rab_resized", .BOOLEAN, true);
        expect_global("has_subclass", .BOOLEAN, true);
        expect_global("sub_values_count", .NUMBER, 10.0);
        expect_global("sub_first", .NUMBER, 0.0);
        expect_global("sub_last", .NUMBER, 18.0);
    });

    test("resizable buffer typed array destructuring bounds checks", () => {
        code := #string JS
            const byteBuffer = new ArrayBuffer(4, { maxByteLength: 8 });
            const fixedView = new Uint8Array(byteBuffer, 0, 4);
            const offsetView = new Uint8Array(byteBuffer, 2, 2);
            const trackingView = new Uint8Array(byteBuffer, 0);
            const trackingOffsetView = new Uint8Array(byteBuffer, 2);
            const writerView = new Uint8Array(byteBuffer);
            writerView[0] = 1;
            writerView[1] = 2;
            writerView[2] = 3;
            writerView[3] = 4;

            let [firstByte, secondByte, thirdByte, fourthByte, pastEndByte] = fixedView;

            byteBuffer.resize(3);
            let fixedThrew = false;
            try {
                let [valueA] = fixedView;
            } catch (error) {
                fixedThrew = error instanceof TypeError;
            }

            let offsetThrew = false;
            try {
                let [valueB] = offsetView;
            } catch (error) {
                offsetThrew = error instanceof TypeError;
            }

            let [tracked0, tracked1, tracked2, tracked3] = trackingView;
            let [trackedOffset0, trackedOffset1] = trackingOffsetView;

            byteBuffer.resize(0);
            let zeroTrackingOffsetThrew = false;
            try {
                let [valueC] = trackingOffsetView;
            } catch (error) {
                zeroTrackingOffsetThrew = error instanceof TypeError;
            }
            let [zeroTracked] = trackingView;

            byteBuffer.resize(6);
            let [regrown0, regrown1, regrown2, regrown3] = fixedView;

            const bigIntBuffer = new ArrayBuffer(32, { maxByteLength: 64 });
            const bigIntFixed = new BigInt64Array(bigIntBuffer, 0, 4);
            bigIntFixed[0] = BigInt(7);
            bigIntFixed[1] = BigInt(9);
            let [bigFirst, bigSecond] = bigIntFixed;
            let bigSum = Number(bigFirst) + Number(bigSecond);
            bigIntBuffer.resize(16);
            let bigThrew = false;
            try {
                let [bigValue] = bigIntFixed;
            } catch (error) {
                bigThrew = error instanceof TypeError;
            }
        JS;

        run_test(code);
        expect_global("firstByte", .NUMBER, 1.0);
        expect_global("fourthByte", .NUMBER, 4.0);
        expect_global("pastEndByte", .UNDEFINED, null);
        expect_global("fixedThrew", .BOOLEAN, true);
        expect_global("offsetThrew", .BOOLEAN, true);
        expect_global("tracked0", .NUMBER, 1.0);
        expect_global("tracked2", .NUMBER, 3.0);
        expect_global("tracked3", .UNDEFINED, null);
        expect_global("trackedOffset0", .NUMBER, 3.0);
        expect_global("trackedOffset1", .UNDEFINED, null);
        expect_global("zeroTrackingOffsetThrew", .BOOLEAN, true);
        expect_global("zeroTracked", .UNDEFINED, null);
        expect_global("regrown0", .NUMBER, 0.0);
        expect_global("regrown3", .NUMBER, 0.0);
        expect_global("bigSum", .NUMBER, 16.0);
        expect_global("bigThrew", .BOOLEAN, true);
    });
}

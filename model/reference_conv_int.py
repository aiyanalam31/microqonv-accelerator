import numpy as np


def validate_int8(values, expected_shape, name):
    array = np.asarray(values)

    if array.shape != expected_shape:
        raise ValueError(f"{name} must have shape {expected_shape}, " f"got {array.shape}")

    if not np.issubdtype(array.dtype, np.integer):
        raise TypeError(f"{name} must contain integers")

    if np.any(array < -128) or np.any(array > 127):
        raise ValueError(f"{name} values must be between -128 and 127")

    return array


def conv2d_int8(image, kernel):
    """
    Reference for the current image_conv hardware.

    Input:
        image:  4x4 signed INT8 values
        kernel: 3x3 signed INT8 values

    Output:
        2x2 signed INT32 results

    Stride: 1
    Padding: none
    Bias: none
    Kernel is applied without flipping, as in the RTL.
    """

    image = validate_int8(image, (4, 4), "image")
    kernel = validate_int8(kernel, (3, 3), "kernel")

    output = np.zeros((2, 2), dtype=np.int32)

    for output_row in range(2):
        for output_col in range(2):
            accumulator = 0

            for kernel_row in range(3):
                for kernel_col in range(3):
                    # Convert to Python integers before arithmetic.
                    # Multiplying NumPy INT8 values directly can overflow.
                    activation = int(image[output_row + kernel_row, output_col + kernel_col,])

                    weight = int(kernel[kernel_row, kernel_col])

                    accumulator += activation * weight

            output[output_row, output_col] = accumulator

    return output


if __name__ == "__main__":
    image = np.arange(1, 17, dtype=np.int32).reshape(4, 4)

    tests = [
        (
            "All-ones kernel",
            image,
            np.ones((3, 3), dtype=np.int32),
            [[54, 63], [90, 99]],
        ),
        (
            "Mixed-sign kernel",
            image,
            np.array([
                [1, -1, 1],
                [-1, 1, -1],
                [1, -1, 1],
            ]),
            [[6, 7], [10, 11]],
        ),
        (
            "Negative activations",
            -image,
            np.full((3, 3), 2, dtype=np.int32),
            [[-108, -126], [-180, -198]],
        ),
        (
            "Minimum INT8 operands",
            np.full((4, 4), -128, dtype=np.int32),
            np.full((3, 3), -128, dtype=np.int32),
            [[147456, 147456], [147456, 147456]],
        ),
        (
            "Opposite-sign boundary operands",
            np.full((4, 4), -128, dtype=np.int32),
            np.full((3, 3), 127, dtype=np.int32),
            [[-146304, -146304], [-146304, -146304]],
        ),
    ]

    for name, test_image, test_kernel, expected in tests:
        actual = conv2d_int8(test_image, test_kernel)

        np.testing.assert_array_equal(
            actual,
            np.asarray(expected, dtype=np.int32),
            err_msg=name,
        )

        print(f"PASS: {name}")
        print(actual)

    print(f"\nAll {len(tests)} reference tests passed.")
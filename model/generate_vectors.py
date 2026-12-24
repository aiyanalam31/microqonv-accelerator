import argparse
import json
from pathlib import Path

import numpy as np

from reference_conv_int import conv2d_int8


def write_hex(path, values, bits):
    """Write two's-complement values, one hexadecimal word per line."""
    mask = (1 << bits) - 1
    digits = bits // 4

    with path.open("w", encoding="utf-8") as file:
        for value in values:
            file.write(f"{int(value) & mask:0{digits}x}\n")


def generate_vectors(output_dir, random_cases, seed):
    if random_cases < 0:
        raise ValueError("random_cases must be nonnegative")

    output_dir.mkdir(parents=True, exist_ok=True)

    rng = np.random.default_rng(seed)
    cases = []

    image = np.arange(1, 17, dtype=np.int32).reshape(4, 4)

    # Directed cases with known arithmetic behavior.
    cases.append((
        "all_ones",
        image.copy(),
        np.ones((3, 3), dtype=np.int32),
    ))

    cases.append((
        "mixed_sign",
        image.copy(),
        np.array([
            [1, -1, 1],
            [-1, 1, -1],
            [1, -1, 1],
        ], dtype=np.int32),
    ))

    cases.append((
        "negative_activations",
        -image,
        np.full((3, 3), 2, dtype=np.int32),
    ))

    cases.append((
        "minimum_operands",
        np.full((4, 4), -128, dtype=np.int32),
        np.full((3, 3), -128, dtype=np.int32),
    ))

    cases.append((
        "opposite_sign_boundaries",
        np.full((4, 4), -128, dtype=np.int32),
        np.full((3, 3), 127, dtype=np.int32),
    ))

    cases.append((
        "zero_kernel",
        image.copy(),
        np.zeros((3, 3), dtype=np.int32),
    ))

    # Full signed INT8 range: upper bound is exclusive.
    for index in range(random_cases):
        cases.append((
            f"random_{index:03d}",
            rng.integers(-128, 128, size=(4, 4), dtype=np.int32),
            rng.integers(-128, 128, size=(3, 3), dtype=np.int32),
        ))

    images = []
    weights = []
    expected = []
    manifest_cases = []

    for index, (name, case_image, case_kernel) in enumerate(cases):
        case_output = conv2d_int8(case_image, case_kernel)

        # Row-major storage matches the RTL memory interface.
        images.extend(case_image.flatten().tolist())
        weights.extend(case_kernel.flatten().tolist())
        expected.extend(case_output.flatten().tolist())

        manifest_cases.append({
            "index": index,
            "name": name,
            "image_offset": index * 16,
            "weight_offset": index * 9,
            "expected_offset": index * 4,
            "expected_outputs": case_output.flatten().tolist(),
        })

    write_hex(output_dir / "images.hex", images, 8)
    write_hex(output_dir / "weights.hex", weights, 8)
    write_hex(output_dir / "expected.hex", expected, 32)

    # One 32-bit word containing the number of test cases.
    write_hex(output_dir / "case_count.hex", [len(cases)], 32)

    manifest = {
        "seed": seed,
        "random_cases": random_cases,
        "total_cases": len(cases),
        "image_shape": [4, 4],
        "kernel_shape": [3, 3],
        "output_shape": [2, 2],
        "storage_order": "row-major",
        "cases": manifest_cases,
    }

    (output_dir / "manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n",
        encoding="utf-8",
    )

    print(f"Generated {len(cases)} cases")
    print(f"Images:   {len(images)} INT8 values")
    print(f"Weights:  {len(weights)} INT8 values")
    print(f"Expected: {len(expected)} INT32 values")
    print(f"Saved to: {output_dir.resolve()}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "vectors",
    )
    parser.add_argument("--random-cases", type=int, default=100)
    parser.add_argument("--seed", type=int, default=337)

    args = parser.parse_args()

    generate_vectors(
        output_dir=args.output,
        random_cases=args.random_cases,
        seed=args.seed,
    )
import numpy as np

from reference_conv import conv2d_reference


def im2col(x, Kh, Kw):
    """
    Convert an NCHW activation tensor into an im2col matrix.

    x: [N, Cin, H, W]

    returns:
        x_col: [Cin * Kh * Kw, N * Hout * Wout]
    """

    N, Cin, H, W = x.shape

    Hout = H - Kh + 1
    Wout = W - Kw + 1

    rows = Cin * Kh * Kw
    cols = N * Hout * Wout

    x_col = np.zeros((rows, cols), dtype=x.dtype)

    col_idx = 0

    for n in range(N):
        for h in range(Hout):
            for w in range(Wout):

                patch = x[
                    n,
                    :,
                    h:h + Kh,
                    w:w + Kw
                ]

                x_col[:, col_idx] = patch.flatten()

                col_idx += 1

    return x_col


def conv2d_im2col(x, weights):
    """
    Perform convolution using im2col + matrix multiplication.
    """

    Cout, Cin, Kh, Kw = weights.shape

    # Convert activations into im2col representation
    x_col = im2col(x, Kh, Kw)

    # Flatten each convolution filter into one row
    w_flat = weights.reshape(Cout, Cin * Kh * Kw)

    # Convolution becomes GEMM
    y_flat = w_flat @ x_col

    N, _, H, W = x.shape

    Hout = H - Kh + 1
    Wout = W - Kw + 1

    # y_flat is:
    # [Cout, N * Hout * Wout]
    #
    # Convert it back to:
    # [N, Cout, Hout, Wout]

    y = y_flat.reshape(
        Cout,
        N,
        Hout,
        Wout
    ).transpose(1, 0, 2, 3)

    return y


if __name__ == "__main__":

    N = 2
    Cin = 2
    H = 4
    W = 4

    Cout = 1
    Kh = 2
    Kw = 2

    x = np.arange(
        N * Cin * H * W,
        dtype=np.float32
    ).reshape(N, Cin, H, W)

    weights = np.ones(
        (Cout, Cin, Kh, Kw),
        dtype=np.float32
    )

    # Golden reference
    y_reference = conv2d_reference(x, weights)

    # im2col implementation
    x_col = im2col(x, Kh, Kw)
    y_im2col = conv2d_im2col(x, weights)

    print("Original input shape:", x.shape)
    print("im2col shape:", x_col.shape)

    print("\nim2col matrix:")
    print(x_col)

    print("\nReference output:")
    print(y_reference)

    print("\nim2col output:")
    print(y_im2col)

    print(
        "\nOutputs match:",
        np.allclose(y_reference, y_im2col)
    )
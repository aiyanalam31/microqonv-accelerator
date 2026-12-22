import numpy as np


def conv2d_reference(x, w):
    """
    Simple NCHW convolution.
    Stride = 1
    Padding = 0

    x: [N, Cin, H, W]
    w: [Cout, Cin, Kh, Kw]
    """

    N, Cin, H, W = x.shape
    Cout, Cin_w, Kh, Kw = w.shape

    assert Cin == Cin_w

    Hout = H - Kh + 1
    Wout = W - Kw + 1

    y = np.zeros((N, Cout, Hout, Wout), dtype=np.float32)

    for n in range(N):
        for cout in range(Cout):
            for h in range(Hout):
                for ww in range(Wout):

                    acc = 0.0

                    for cin in range(Cin):
                        for kh in range(Kh):
                            for kw in range(Kw):

                                acc += (
                                    x[n, cin, h + kh, ww + kw]
                                    * w[cout, cin, kh, kw]
                                )

                    y[n, cout, h, ww] = acc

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

    w = np.ones(
        (Cout, Cin, Kh, Kw),
        dtype=np.float32
    )

    y = conv2d_reference(x, w)

    print("Input shape:", x.shape)
    print("Weight shape:", w.shape)
    print("Output shape:", y.shape)

    print("\nInput:")
    print(x)

    print("\nOutput:")
    print(y)
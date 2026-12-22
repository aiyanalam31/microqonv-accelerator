import numpy as np


def channel_batch_first(x):
    """
    Convert an NCHW tensor into a spatial-major,
    channel-batch representation.

    Input:
        x[n, c, h, w]

    Output:
        x_cbf[h, w, c, n]

    At every spatial location (h, w), values across
    channels and batch elements are stored together.
    """

    return x.transpose(2, 3, 1, 0).copy()

def conv2d_cbf_streaming(x_cbf, weights):
    """
    Perform convolution directly from the channel-batch-first
    activation layout without materializing an im2col matrix.

    x_cbf: [H, W, Cin, N]
    weights: [Cout, Cin, Kh, Kw]

    returns:
        y: [N, Cout, Hout, Wout]
    """

    H, W, Cin, N = x_cbf.shape
    Cout, Cin_w, Kh, Kw = weights.shape

    assert Cin == Cin_w

    Hout = H - Kh + 1
    Wout = W - Kw + 1

    y = np.zeros(
        (N, Cout, Hout, Wout),
        dtype=np.float32
    )

    for n in range(N):
        for cout in range(Cout):
            for h in range(Hout):
                for w in range(Wout):

                    acc = 0.0

                    for kh in range(Kh):
                        for kw in range(Kw):
                            for cin in range(Cin):

                                activation = x_cbf[
                                    h + kh,
                                    w + kw,
                                    cin,
                                    n
                                ]

                                weight = weights[
                                    cout,
                                    cin,
                                    kh,
                                    kw
                                ]

                                acc += activation * weight

                    y[n, cout, h, w] = acc

    return y

if __name__ == "__main__":

    N = 2
    Cin = 2
    H = 4
    W = 4

    x = np.arange(
        N * Cin * H * W,
        dtype=np.float32
    ).reshape(N, Cin, H, W)

    x_cbf = channel_batch_first(x)

    print("Original NCHW shape:")
    print(x.shape)

    print("\nChannel-batch-first shape:")
    print(x_cbf.shape)

    print("\nValues at spatial location (0, 0):")
    print(x_cbf[0, 0])

    print("\nValues at spatial location (0, 1):")
    print(x_cbf[0, 1])

    print("\nFlattened memory representation:")
    print(x_cbf.flatten())

    print("\nElement counts:")
    print("Original:", x.size)
    print("Channel-batch-first:", x_cbf.size)
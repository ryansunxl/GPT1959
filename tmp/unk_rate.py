import numpy as np
t = np.load("data/small_tokens.npy")
print("tokens", len(t), "unk share", round(float((t == 0).mean()), 4))

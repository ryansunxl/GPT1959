"""GPT1959 reference model (PyTorch).

This is the authoritative Python implementation of the GPT1959 math. The COBOL
forward pass (cobol/forward-pd.cpy) mirrors it operation for operation, so keep
the two in sync:

    * word-level token embedding + learned absolute position embedding
    * pre-LN transformer blocks with a single causal attention head
    * ReLU MLP (dim -> hidden_dim -> dim)
    * final LayerNorm, then an output projection tied to the token embedding

All LayerNorms use eps=1e-5 (biased variance, as nn.LayerNorm does). Attention is
written out explicitly (scores, causal mask, softmax, weighted sum) rather than via
F.scaled_dot_product_attention so it reads exactly like the COBOL loops.

The constructor takes any object with attributes
``dim, n_layers, vocab_size, seq_len, hidden_dim``.

Parameter names were chosen so that, per layer, ``named_parameters()`` yields the
export order from the design: ln1 (g, b), wq, wk, wv, wo (weight, bias each),
ln2 (g, b), w1, w2 (weight, bias each).
"""

import math

import torch
import torch.nn as nn
import torch.nn.functional as F

LN_EPS = 1e-5


class Block(nn.Module):
    """One transformer layer: pre-LN attention + residual, pre-LN MLP + residual."""

    def __init__(self, cfg):
        super().__init__()
        dim, hidden = cfg.dim, cfg.hidden_dim
        # LayerNorm before attention: rescales each position's vector to zero mean
        # and unit variance (then a learned gain/bias) so attention sees stable inputs.
        self.ln1 = nn.LayerNorm(dim, eps=LN_EPS)
        # Query projection: what each position is "looking for" in other positions.
        self.wq = nn.Linear(dim, dim, bias=True)
        # Key projection: what each position "offers" to be matched against queries.
        self.wk = nn.Linear(dim, dim, bias=True)
        # Value projection: the information a position passes on when attended to.
        self.wv = nn.Linear(dim, dim, bias=True)
        # Output projection: mixes the attention result back into the residual stream.
        self.wo = nn.Linear(dim, dim, bias=True)
        # LayerNorm before the MLP, same role as ln1 but for the feed-forward part.
        self.ln2 = nn.LayerNorm(dim, eps=LN_EPS)
        # MLP expand layer: per-position transform up to a wider hidden space.
        self.w1 = nn.Linear(dim, hidden, bias=True)
        # MLP contract layer: back down to dim so it can be added to the residual.
        self.w2 = nn.Linear(hidden, dim, bias=True)
        self.scale = dim ** -0.5  # attention scale 1/sqrt(dim)

    def attention(self, a):
        """Single-head causal self-attention on a (B, n, dim) tensor."""
        n = a.size(-2)
        q = self.wq(a)
        k = self.wk(a)
        v = self.wv(a)
        # score[p, j] = (q[p] . k[j]) / sqrt(dim)
        scores = (q @ k.transpose(-2, -1)) * self.scale
        # Causal mask: position p may only look at positions j <= p (itself and earlier),
        # so the model can never peek at the tokens it is trying to predict.
        mask = torch.ones(n, n, dtype=torch.bool, device=a.device).tril()
        scores = scores.masked_fill(~mask, float("-inf"))
        # Max-subtracted softmax over the allowed positions (torch.softmax is stable).
        probs = torch.softmax(scores, dim=-1)
        # ctx[p] = sum_j prob[p, j] * v[j]
        ctx = probs @ v
        return self.wo(ctx)

    def forward(self, x):
        # Attention block: x = x + Wo(attn(LN1(x)))  (residual keeps the original signal)
        x = x + self.attention(self.ln1(x))
        # MLP block: x = x + W2(relu(W1(LN2(x))))
        x = x + self.w2(F.relu(self.w1(self.ln2(x))))
        return x


class GPT1959(nn.Module):
    """Single-head, pre-LN, ReLU-MLP GPT-2. Output projection tied to wte."""

    def __init__(self, cfg):
        super().__init__()
        self.cfg = cfg
        # Token embedding: one learned dim-length vector per vocabulary word.
        # Also reused (tied) as the output projection that scores every word.
        self.wte = nn.Embedding(cfg.vocab_size, cfg.dim)
        # Position embedding: one learned vector per slot 0..seq_len-1, so the model
        # knows word order (attention by itself is order-blind).
        self.wpe = nn.Embedding(cfg.seq_len, cfg.dim)
        # The stack of transformer layers that build up contextual meaning.
        self.layers = nn.ModuleList(Block(cfg) for _ in range(cfg.n_layers))
        # Final LayerNorm applied before turning vectors into word scores.
        self.lnf = nn.LayerNorm(cfg.dim, eps=LN_EPS)
        # NOTE: no separate head and no output bias; logits = x @ wte.weight.T (tied).
        self.apply(self._init_weights)

    @staticmethod
    def _init_weights(m):
        if isinstance(m, (nn.Linear, nn.Embedding)):
            nn.init.normal_(m.weight, mean=0.0, std=0.02)
        if isinstance(m, nn.Linear) and m.bias is not None:
            nn.init.zeros_(m.bias)

    def forward(self, idx):
        """idx: (n,) or (B, n) token IDs. Returns (n, V) or (B, n, V) logits.

        If more than seq_len tokens are given, only the last seq_len are used.
        """
        squeeze = idx.dim() == 1
        if squeeze:
            idx = idx.unsqueeze(0)
        if idx.size(1) > self.cfg.seq_len:
            idx = idx[:, -self.cfg.seq_len:]
        n = idx.size(1)
        pos = torch.arange(n, device=idx.device)
        x = self.wte(idx) + self.wpe(pos)  # token + position
        for blk in self.layers:
            x = blk(x)
        x = self.lnf(x)
        logits = x @ self.wte.weight.T  # tied projection
        return logits.squeeze(0) if squeeze else logits

    def num_params(self):
        return sum(p.numel() for p in self.parameters())


def expected_param_count(cfg):
    """Total parameter count P from the design's formula."""
    d, L, V, S, H = cfg.dim, cfg.n_layers, cfg.vocab_size, cfg.seq_len, cfg.hidden_dim
    per_layer = 2 * d + 4 * d * d + 4 * d + 2 * d + (H * d + H) + (d * H + d)
    return V * d + S * d + L * per_layer + 2 * d


if __name__ == "__main__":
    # Smoke test: shapes, parameter count, causality.
    from types import SimpleNamespace

    torch.manual_seed(0)
    cfg = SimpleNamespace(dim=16, n_layers=2, vocab_size=50, seq_len=12, hidden_dim=32)
    model = GPT1959(cfg).double().eval()
    assert model.num_params() == expected_param_count(cfg), model.num_params()

    idx = torch.randint(0, cfg.vocab_size, (10,))
    with torch.no_grad():
        out = model(idx)
        assert out.shape == (10, cfg.vocab_size) and out.dtype == torch.float64
        batched = model(idx.repeat(3, 1))
        assert batched.shape == (3, 10, cfg.vocab_size)
        assert torch.allclose(batched[1], out)

        idx2 = idx.clone()
        idx2[6:] = (idx2[6:] + 1) % cfg.vocab_size
        out2 = model(idx2)
        assert torch.equal(out[:6], out2[:6]), "causality violated"
        assert not torch.allclose(out[6:], out2[6:])

        long_idx = torch.randint(0, cfg.vocab_size, (20,))
        assert torch.equal(model(long_idx), model(long_idx[-cfg.seq_len:]))
    print("model.py smoke test OK, params =", model.num_params())

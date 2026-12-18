# Aktor Lab: lossless repack of the ternary TQ1_0 tensors of loyal-6gb.gguf into Q2_0 (block 64, fp16 scale, codes 0..2 = -1/0/+1).
# TQ1_0 block = 256 trits + one fp16 d. Each Q2_0 block of 64 gets the same fp16 d (raw bytes copied) and the same trit codes, so every
# weight value d*(code-1) is unchanged. Code 3 (+2) is never used. All other tensors and all KV pairs are copied byte for byte.
# usage: repack_q2.py <in.gguf> <out.gguf> <gguf-py path>
import os
import sys
sys.path.insert(0, sys.argv[3])
import numpy as np
from gguf import GGUFReader, GGUFWriter, GGMLQuantizationType, GGUFValueType
from gguf.constants import Keys

src, dst = sys.argv[1], sys.argv[2]
if os.path.lexists(dst) or os.path.realpath(src) == os.path.realpath(dst):
    raise SystemExit("Output must be a new file, distinct from the input.")
r = GGUFReader(src)

def tq1_codes(raw):
    # raw: uint8 (n_blocks, 54) -> uint8 codes (n_blocks, 256) in 0..2, plus raw fp16 d bytes (n_blocks, 2)
    nb = raw.shape[0]
    qs, rest = raw[:, :48], raw[:, 48:]
    qh, d = rest[:, :4], rest[:, 4:6]
    qs0, qs1 = qs[:, :32], qs[:, 32:]
    m5 = np.array([1, 3, 9, 27, 81], dtype=np.uint8).reshape((1, 1, 5, 1))
    q0 = (qs0.reshape((nb, -1, 1, 32)) * m5).reshape((nb, -1))
    q1 = (qs1.reshape((nb, -1, 1, 16)) * m5).reshape((nb, -1))
    qhh = (qh.reshape((nb, -1, 1, 4)) * np.array([1, 3, 9, 27], dtype=np.uint8).reshape((1, 1, 4, 1))).reshape((nb, -1))
    q = np.concatenate([q0, q1, qhh], axis=-1)
    codes = ((q.astype(np.uint16) * 3) >> 8).astype(np.uint8)
    assert codes.max() <= 2
    return codes, d

def to_q2(codes, d):
    nb = codes.shape[0]
    c = codes.reshape((nb * 4, 16, 4)) << np.array([0, 2, 4, 6], dtype=np.uint8)
    qs = c[..., 0] | c[..., 1] | c[..., 2] | c[..., 3]            # (nb*4, 16)
    dd = np.repeat(d, 4, axis=0)                                    # (nb*4, 2)
    return np.concatenate([dd, qs], axis=-1)                        # (nb*4, 18)

arch = r.fields["general.architecture"].contents()
w = GGUFWriter(dst, arch, use_temp_file=os.environ.get("REPACK_TEMPFILE") == "1")
for f in r.fields.values():
    if f.name in ("general.architecture",) or f.name.startswith("GGUF."):
        continue
    vt = f.types[0]
    if vt == GGUFValueType.ARRAY:
        w.add_key_value(f.name, f.contents(), vt, sub_type=f.types[-1])
    else:
        w.add_key_value(f.name, f.contents(), vt)

n_rep = 0
for t in r.tensors:
    shape = [int(x) for x in reversed(t.shape)]  # numpy order
    if t.tensor_type == GGMLQuantizationType.TQ1_0:
        raw = np.asarray(t.data, dtype=np.uint8).reshape((-1, 54))
        codes, d = tq1_codes(raw)
        q2 = to_q2(codes, d)
        row_blocks = shape[-1] // 64
        arr = q2.reshape(shape[:-1] + [row_blocks * 18])
        w.add_tensor(t.name, arr, raw_shape=arr.shape, raw_dtype=GGMLQuantizationType.Q2_0)
        n_rep += 1
    else:
        arr = np.asarray(t.data)
        w.add_tensor(t.name, arr, raw_shape=arr.shape, raw_dtype=t.tensor_type)
print("repacked tensors", n_rep)
w.write_header_to_file(); w.write_kv_data_to_file(); w.write_tensors_to_file(progress=False); w.close()
print("written", dst)

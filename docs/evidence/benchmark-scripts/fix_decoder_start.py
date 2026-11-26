"""Root-cause proof: Marian must start decoding from <pad> (id 58670), not </s> (id 0).

CTranslate2's TransformersConverter wrote `decoder_start_token: "</s>"`, while the HF
config says decoder_start_token_id=58670 (<pad>). Starting from the EOS token is what
produced the loop-degenerate translations. Fix: expose <pad> in the ct2 vocab and point
decoder_start_token at it, then re-run the same fixtures.
"""
import json
import shutil
import time
from pathlib import Path

import ctranslate2
import sentencepiece as spm

BASE = Path("/home/user/.hermes/cache/scratch/hid-bench")
MODELS = BASE / "models" / "direct"
spec = json.loads((BASE / "fixtures" / "speech.json").read_text())


def patch_model(src_name: str, dst_name: str) -> Path:
    src, dst = MODELS / src_name, MODELS / dst_name
    if dst.exists():
        shutil.rmtree(dst)
    shutil.copytree(src, dst)
    vocab = json.loads((dst / "shared_vocabulary.json").read_text())
    if "<pad>" not in vocab:
        vocab.append("<pad>")          # id 58670, exactly what the HF config names
    (dst / "shared_vocabulary.json").write_text(json.dumps(vocab))
    cfg = json.loads((dst / "config.json").read_text())
    cfg["decoder_start_token"] = "<pad>"
    (dst / "config.json").write_text(json.dumps(cfg, indent=2))
    print(f"{dst.name}: vocab={len(vocab)} decoder_start_token=<pad> "
          f"(pad index {vocab.index('<pad>')})")
    return dst


for pair, src_name in (("hu-de", "hu-de-ct2"), ("de-hu", "de-hu-int8")):
    dst = patch_model(src_name, f"{pair}-fixed")
    src_lang = pair.split("-")[0]
    translator = ctranslate2.Translator(str(dst), device="cpu", compute_type="int8",
                                        inter_threads=1, intra_threads=2)
    sp_src = spm.SentencePieceProcessor(model_file=str(dst / "source.spm"))
    sp_tgt = spm.SentencePieceProcessor(model_file=str(dst / "target.spm"))
    print(f"--- {pair} int8, decoder_start=<pad> ---")
    for item in spec[src_lang]:
        tokens = sp_src.encode(item["ref"], out_type=str)
        t0 = time.perf_counter()
        out = translator.translate_batch([tokens], beam_size=4, max_decoding_length=256)
        ms = (time.perf_counter() - t0) * 1000
        print(f"  {item['id']:>16} {ms:7.1f}ms -> {sp_tgt.decode(out[0].hypotheses[0])}")

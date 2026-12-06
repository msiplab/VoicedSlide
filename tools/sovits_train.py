# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Shogo Muramatsu
"""GPT-SoVITS を講師の声で学習し直す (微調整)。webui.py の「一括の前処理 → SoVITS の学習 → GPT の学習」と同じ手順

    <GPT-SoVITS>/.venv/bin/python tools/sovits_train.py --root <GPT-SoVITS> --list samples.list --exp lecturer

--list : 「WAV のパス|話者|言語|文」の一覧 (vs.voiceSamples が書く samples.list)。言語は ja
--exp  : 実験の名前 (GPT-SoVITS の logs/<名前> に途中のファイル、SoVITS_weights_<版>/ と GPT_weights_<版>/ にモデル)
最後に「SOVITS_WEIGHTS <パス>」「GPT_WEIGHTS <パス>」を出す (sovits_tts.py の --sovits / --gpt に渡す)。
すべて PC の中で行う (音声も文も外に出さない)。
学習した声のモデルは本人の声なので公開・共有しない。途中のファイルとモデルのフォルダは、本人だけが読める権限にする。
"""
import argparse
import glob
import json
import os
import subprocess
import sys


def private(path):
    """本人だけが読み書きできるようにする (講師の声のデータとモデル。Windows では何もしない)"""
    if os.name != "posix" or not os.path.exists(path):
        return
    for r, ds, fs in os.walk(path):
        os.chmod(r, 0o700)
        for f in fs:
            os.chmod(os.path.join(r, f), 0o600)


def wav_path(p, list_dir):
    """一覧の WAV のパス: 絶対パスでそのファイルがあればそれ。なければ一覧のフォルダからの相対、
    それもなければ一覧のフォルダの同じ名前 (別の PC で録って、フォルダごとコピーしたとき。Windows の \\ も扱う)"""
    if os.path.isabs(p) and os.path.isfile(p):
        return p
    q = os.path.join(list_dir, p.replace("\\", "/"))
    if os.path.isfile(q):
        return q
    return os.path.join(list_dir, p.replace("\\", "/").split("/")[-1])


def pyenv_vars():
    # 前処理・学習のスクリプトが GPT-SoVITS の部品 (text など) を読めるように (webui.py と同じ)
    root = os.getcwd()
    return {"PYTHONPATH": os.pathsep.join([root, os.path.join(root, "GPT_SoVITS"), os.environ.get("PYTHONPATH", "")])}


def run(py, script, env):
    e = dict(os.environ, **pyenv_vars(), **{k: str(v) for k, v in env.items()})
    r = subprocess.run([py, "-s", script], env=e)
    if r.returncode != 0:
        sys.exit(f"失敗: {script}")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--root", required=True)
    p.add_argument("--list", required=True)
    p.add_argument("--exp", default="lecturer")
    p.add_argument("--version", default="v2ProPlus")
    p.add_argument("--s2-epochs", type=int, default=8)
    p.add_argument("--s1-epochs", type=int, default=15)
    p.add_argument("--batch", type=int, default=8)
    a = p.parse_args()

    lst = os.path.abspath(a.list)
    # WAV のパスを絶対パスにした一覧を、学習のフォルダに作る (一覧からの相対のパス・別の PC のパスも使えるように)
    src_dir = os.path.dirname(lst)
    with open(lst, encoding="utf-8") as f:
        rows = [l.rstrip("\n").split("|", 3) for l in f if l.strip()]
    rows = [[wav_path(q[0], src_dir)] + q[1:] for q in rows if len(q) == 4]
    os.chdir(a.root)
    sys.path.insert(0, a.root)
    sys.path.insert(0, os.path.join(a.root, "GPT_SoVITS"))
    import yaml
    from config import (GPT_weight_version2root, SoVITS_weight_version2root,
                        pretrained_gpt_name, pretrained_sovits_name)

    py = sys.executable
    v = a.version
    opt_dir = f"logs/{a.exp}"
    os.makedirs(opt_dir, exist_ok=True)
    lst = os.path.abspath(f"{opt_dir}/input.list")
    with open(lst, "w", encoding="utf-8") as f:
        f.writelines("|".join(q) + "\n" for q in rows if os.path.isfile(q[0]))
    private(opt_dir)
    pm = "GPT_SoVITS/pretrained_models"
    s2config = "GPT_SoVITS/configs/s2.json" if v not in {"v2Pro", "v2ProPlus"} else f"GPT_SoVITS/configs/s2{v}.json"
    base = dict(inp_text=lst, inp_wav_dir="", exp_name=a.exp, opt_dir=opt_dir, i_part=0, all_parts=1,
                _CUDA_VISIBLE_DEVICES=0, is_half=True, version=v)

    # 1a 文の読み (音素) と BERT の特徴
    if not os.path.exists(f"{opt_dir}/2-name2text.txt"):
        run(py, "GPT_SoVITS/prepare_datasets/1-get-text.py",
            dict(base, bert_pretrained_dir=f"{pm}/chinese-roberta-wwm-ext-large"))
        os.replace(f"{opt_dir}/2-name2text-0.txt", f"{opt_dir}/2-name2text.txt")
    # 1b 音声の特徴 (HuBERT・32 kHz) と、Pro なら話者の特徴 (済んでいれば飛ばす)
    if not os.path.isdir(f"{opt_dir}/4-cnhubert") or not os.listdir(f"{opt_dir}/4-cnhubert"):
        run(py, "GPT_SoVITS/prepare_datasets/2-get-hubert-wav32k.py",
            dict(base, cnhubert_base_dir=f"{pm}/chinese-hubert-base",
                 sv_path=f"{pm}/sv/pretrained_eres2netv2w24s4ep4.ckpt"))
    if "Pro" in v and not (os.path.isdir(f"{opt_dir}/7-sv_cn") and os.listdir(f"{opt_dir}/7-sv_cn")):
        run(py, "GPT_SoVITS/prepare_datasets/2-get-sv.py",
            dict(base, sv_path=f"{pm}/sv/pretrained_eres2netv2w24s4ep4.ckpt"))
    # 1c 音の符号 (semantic)
    if not os.path.exists(f"{opt_dir}/6-name2semantic.tsv"):
        run(py, "GPT_SoVITS/prepare_datasets/3-get-semantic.py",
            dict(base, pretrained_s2G=pretrained_sovits_name[v], s2config_path=s2config))
        with open(f"{opt_dir}/6-name2semantic-0.tsv", encoding="utf8") as f:
            body = f.read().strip("\n")
        with open(f"{opt_dir}/6-name2semantic.tsv", "w", encoding="utf8") as f:
            f.write("item_name\tsemantic_audio\n" + body + "\n")
        os.remove(f"{opt_dir}/6-name2semantic-0.tsv")

    os.makedirs("TEMP", exist_ok=True)
    os.makedirs(SoVITS_weight_version2root[v], exist_ok=True)   # 学習したモデルの書き出し先 (webui は起動時に作る)
    os.makedirs(GPT_weight_version2root[v], exist_ok=True)
    # 2 SoVITS (声質) の学習
    with open(s2config) as f:
        d = json.load(f)
    d["train"].update(batch_size=a.batch, epochs=a.s2_epochs, text_low_lr_rate=0.4,
                      pretrained_s2G=pretrained_sovits_name[v],
                      pretrained_s2D=pretrained_sovits_name[v].replace("s2G", "s2D"),
                      if_save_latest=True, if_save_every_weights=True, save_every_epoch=a.s2_epochs,
                      gpu_numbers="0", grad_ckpt=False, lora_rank=32)
    d["model"]["version"] = v
    d["data"]["exp_dir"] = d["s2_ckpt_dir"] = opt_dir
    d["save_weight_dir"] = SoVITS_weight_version2root[v]
    d["name"] = a.exp
    d["version"] = v
    os.makedirs(f"{opt_dir}/logs_s2_{v}", exist_ok=True)
    with open("TEMP/tmp_s2.json", "w") as f:
        json.dump(d, f)
    trainer = "GPT_SoVITS/s2_train.py" if v in ["v1", "v2", "v2Pro", "v2ProPlus"] else "GPT_SoVITS/s2_train_v3_lora.py"
    r = subprocess.run([py, "-s", trainer, "--config", "TEMP/tmp_s2.json"], env=dict(os.environ, **pyenv_vars(), version=v))
    if r.returncode != 0:
        sys.exit("失敗: SoVITS の学習")

    # 3 GPT (話し方・抑揚) の学習
    with open("GPT_SoVITS/configs/s1longer-v2.yaml") as f:
        y = yaml.load(f, Loader=yaml.FullLoader)
    y["train"].update(batch_size=a.batch, epochs=a.s1_epochs, save_every_n_epoch=a.s1_epochs,
                      if_save_every_weights=True, if_save_latest=True, if_dpo=False,
                      half_weights_save_dir=GPT_weight_version2root[v], exp_name=a.exp)
    y["pretrained_s1"] = pretrained_gpt_name[v]
    y["train_semantic_path"] = f"{opt_dir}/6-name2semantic.tsv"
    y["train_phoneme_path"] = f"{opt_dir}/2-name2text.txt"
    y["output_dir"] = f"{opt_dir}/logs_s1_{v}"
    with open("TEMP/tmp_s1.yaml", "w") as f:
        yaml.dump(y, f, default_flow_style=False)
    r = subprocess.run([py, "-s", "GPT_SoVITS/s1_train.py", "--config_file", "TEMP/tmp_s1.yaml"],
                       env=dict(os.environ, **pyenv_vars(), _CUDA_VISIBLE_DEVICES="0", hz="25hz", version=v))
    if r.returncode != 0:
        sys.exit("失敗: GPT の学習")

    for x in [opt_dir, SoVITS_weight_version2root[v], GPT_weight_version2root[v]]:
        private(x)
    s2 = sorted(glob.glob(f"{SoVITS_weight_version2root[v]}/{a.exp}_e*.pth"), key=os.path.getmtime)
    s1 = sorted(glob.glob(f"{GPT_weight_version2root[v]}/{a.exp}-e*.ckpt"), key=os.path.getmtime)
    print("SOVITS_WEIGHTS", os.path.abspath(s2[-1]) if s2 else "")
    print("GPT_WEIGHTS", os.path.abspath(s1[-1]) if s1 else "")


if __name__ == "__main__":
    main()

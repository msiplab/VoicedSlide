# SPDX-License-Identifier: AGPL-3.0-or-later
# Copyright (c) 2026 Shogo Muramatsu
# このファイルは Style-Bert-VITS2 (AGPL-3.0) を読み込むので、AGPL-3.0 で配る (ほかのファイルは MIT。LICENSE を参照)
"""Style-Bert-VITS2 (JP-Extra) を講師の声で学習する。webui の「データセットの前処理 → 学習」と同じ手順

    <Style-Bert-VITS2>/.venv/bin/python tools/sbv2_train.py --root <Style-Bert-VITS2> --list train.list --name lecturer

--list : 「WAV のパス|話者|言語|文」の一覧 (vs.voiceSamples・vs.trainSave が書く samples.list。sovits_train.py と同じ形)。
         WAV のパスは一覧のフォルダからの相対でもよい (別の PC で録ったフォルダをコピーして使える)
--name : モデルの名前 (Data/<名前> に学習のデータ、model_assets/<名前> にモデル)
--epochs / --batch : 学習の周回数とバッチ (既定 100 周・4。20 分の声で、GPU で 35 分ほど)
--trim : 前後の無音を削る (既定は削らない。学習の声は終わりに間があるものを選んでおく: vs.voiceSamples の unit="cue"・minPause)
最後に「SBV2_MODEL <パス>」を出す (設定の「Style-Bert-VITS2 のモデル」に指定する)。
初めて使う前に、Style-Bert-VITS2 のフォルダで python initialize.py --skip_default_models を実行しておく
(学習の元になる JP-Extra のモデルと、日本語の BERT をダウンロードする)。
すべて PC の中で行う (音声も文も外に出さない)。ログには文を出さない。
学習した声のモデルは本人の声なので公開・共有しない。学習のデータとモデルのフォルダは、本人だけが読める権限にする。
Hugging Face への書き出し (train_ms_jp_extra.py の --repo_id) は使わない。
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys


def run(args, log):
    with open(log, "a", encoding="utf-8") as f:
        r = subprocess.run([sys.executable] + args, stdout=f, stderr=subprocess.STDOUT)
    if r.returncode != 0:
        sys.exit(f"失敗: {args[0]} (ログ: {log})")


def wav_path(p, list_dir):
    """一覧の WAV のパス: 絶対パスでそのファイルがあればそれ。なければ一覧のフォルダからの相対、
    それもなければ一覧のフォルダの同じ名前 (別の PC で録って、フォルダごとコピーしたとき。Windows の \\ も扱う)"""
    if os.path.isabs(p) and os.path.isfile(p):
        return p
    q = os.path.join(list_dir, p.replace("\\", "/"))
    if os.path.isfile(q):
        return q
    return os.path.join(list_dir, p.replace("\\", "/").split("/")[-1])


def private(path):
    """本人だけが読み書きできるようにする (講師の声のデータとモデル。Windows では何もしない)"""
    if os.name != "posix" or not os.path.exists(path):
        return
    for r, ds, fs in os.walk(path):
        os.chmod(r, 0o700)
        for f in fs:
            os.chmod(os.path.join(r, f), 0o600)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--root", required=True)
    p.add_argument("--list", required=True)
    p.add_argument("--name", default="lecturer")
    p.add_argument("--epochs", type=int, default=100)
    p.add_argument("--batch", type=int, default=4)
    p.add_argument("--trim", action="store_true")   # 前後の無音を削る (削ると文の終わりの音まで切れやすいので既定は削らない)
    a = p.parse_args()

    lst = os.path.abspath(a.list)
    os.chdir(a.root)
    d = os.path.join("Data", a.name)
    if os.path.isdir(d):
        sys.exit(f"{d} がすでにあります (別の名前にするか、消してから実行してください)")
    os.makedirs(os.path.join(d, "raw"))
    private(d)
    n = 0
    with open(os.path.join(d, "esd.list"), "w", encoding="utf-8") as o, open(lst, encoding="utf-8") as f:
        for line in f:
            q = line.rstrip("\n").split("|", 3)
            if len(q) < 4:
                continue
            w = wav_path(q[0], os.path.dirname(lst))
            if not os.path.isfile(w):
                continue
            name = os.path.basename(w)
            shutil.copy(w, os.path.join(d, "raw", name))
            o.write(f"{name}|{a.name}|JP|{q[3]}\n")
            n += 1
    print(f"学習の声: {n} 個")
    log = os.path.join(d, "train_s2v.log")
    run(["preprocess_all.py", "-m", a.name, "--use_jp_extra", "-b", str(a.batch), "-e", str(a.epochs),
         "-s", "1000", "--normalize", "--yomi_error", "skip"] + (["--trim"] if a.trim else []), log)
    run(["train_ms_jp_extra.py"], log)
    private(d)                                  # 前処理で増えたファイルも
    private(os.path.join("model_assets", a.name))
    m = sorted(glob.glob(os.path.join("model_assets", a.name, "*.safetensors")), key=os.path.getmtime)
    print("SBV2_MODEL", os.path.abspath(m[-1]) if m else "")


if __name__ == "__main__":
    main()

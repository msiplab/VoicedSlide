<!-- VoicedSlide のセリフのひな形
     使いかた: スライドの PDF と同じフォルダに「<PDF の名前>_script.md」という名前で写します
               (例: lecture.pdf なら lecture_script.md)。アプリで PDF を選ぶと、このセリフも読み込みます。
     書きかた:
       # slide 番号          … ページの区切り (PDF のページ番号)
       ふつうの行             … 読み上げるセリフ
       [*語]                 … 読み上げる瞬間に、スライド上のその語をレーザーポインタで指す。スライドに実際にある語を書く
       [*読み|語]            … 「読み」を読み上げ、スライド上の「語」を指す
       [*0.5,0.4]・[*-]       … 位置を直接指す (読み上げない)・ポインタを消す
       @rate 1.1              … このスライドの話す速さ
       @padBefore 1 / @padAfter 2  … このスライドの前後の間 (秒)
       @en                    … ここから下は英語のセリフ (英語の声・字幕)
       セリフが空のスライド   … 無音で数秒表示します
     この注釈の中は読まれません。 -->

# slide 1
講義の題について説明します。
@en
This lecture is about the title.

# slide 2
今日は、まず[*背景]を説明し、つぎに[*方法]、最後に[*結果]を紹介します。
@en
First the [*background|背景], then the [*method|方法], and finally the [*results|結果].

# slide 3
@rate 1.1
ここに、このスライドのセリフを書きます。[*キーワード]を角かっこで囲むと、ポインタがその語を指します。

# slide 4
@padAfter 2
[*まとめ]です。ご清聴ありがとうございました。
@en
That's the [*summary|まとめ]. Thank you for your attention.

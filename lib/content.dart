// GENERATED from content_src.json by tool_gen_content.py - do not edit by hand.
// Content layer: tips, education articles, DHI questionnaire (record-only).
// English fallback; zh hand-written; zh_Hant machine-converted (OpenCC s2tw),
// native proofread scheduled with the other locales before release.

class LText {
  final String en, zh, zhHant;
  const LText(this.en, this.zh, this.zhHant);
  String pick(String code) => code == 'zh' ? zh : code == 'zh_Hant' ? zhHant : en;
}

class Tip {
  final String id;
  final LText title, body;
  const Tip(this.id, this.title, this.body);
}

const tips = <Tip>[
  Tip("sit_first", LText("Sit or lie down first", "发作时先坐下或躺下", "發作時先坐下或躺下"), LText("When an attack starts, sit or lie down before doing anything else - falls, not dizziness itself, cause most injuries.", "发作一起，先坐下或躺下再做别的——造成伤害的往往不是晕本身，而是跌倒。", "發作一起，先坐下或躺下再做別的——造成傷害的往往不是暈本身，而是跌倒。")),
  Tip("good_light", LText("Record in good light", "录制时光线要够", "錄製時光線要夠"), LText("Face a window or a lamp when recording: in dim light the camera cannot capture eye movements clearly.", "录制时面对窗户或灯光：光线太暗，摄像头拍不清眼球的运动。", "錄製時面對窗戶或燈光：光線太暗，攝像頭拍不清眼球的運動。")),
  Tip("family_holds", LText("A helper films better", "家人帮忙录更稳", "家人幫忙錄更穩"), LText("During an attack, a family member holding the phone gets a steadier, better-framed video than self-recording.", "发作时由家人持机录制，画面更稳、双眼更容易保持在画面内。", "發作時由家人持機錄製，畫面更穩、雙眼更容易保持在畫面內。")),
  Tip("two_feelings", LText("Spinning is not light-headedness", "天旋地转和头昏不是一回事", "天旋地轉和頭昏不是一回事"), LText("Spinning (the room moves) and light-headedness (feeling faint) point your doctor in different directions - note which one you felt.", "天旋地转（周围在转）和头昏发飘（像要晕倒）提示的方向不同——记下当时是哪一种。", "天旋地轉（周圍在轉）和頭昏發飄（像要暈倒）提示的方向不同——記下當時是哪一種。")),
  Tip("bppv_basics", LText("Ear-stone episodes are brief", "耳石症的发作通常很短", "耳石症的發作通常很短"), LText("BPPV attacks are usually triggered by rolling over in bed or looking up, and typically last under a minute.", "耳石症（BPPV）常在床上翻身或抬头时发作，一般持续不到一分钟。", "耳石症（BPPV）常在床上翻身或抬頭時發作，一般持續不到一分鐘。")),
  Tip("meniere_signals", LText("Ear signals travel with some attacks", "有些发作带着耳朵信号", "有些發作帶著耳朵信號"), LText("One-sided ear fullness, ringing and fluctuating hearing often travel with attacks - record them in the attack form.", "单侧耳闷、耳鸣、听力忽好忽坏常与发作相伴——发作后在记录里勾上。", "單側耳悶、耳鳴、聽力忽好忽壞常與發作相伴——發作後在記錄裡勾上。")),
  Tip("sleep_trigger", LText("Sleep and stress are common triggers", "睡不好和压力是常见诱因", "睡不好和壓力是常見誘因"), LText("Poor sleep and stress are among the most reported triggers; the daily check-in helps you spot your own pattern.", "睡眠差和精神压力是最常被报告的诱因；坚持每日打卡，容易看出自己的规律。", "睡眠差和精神壓力是最常被報告的誘因；堅持每日打卡，容易看出自己的規律。")),
  Tip("stand_stages", LText("Stand up in stages", "起身分三步", "起身分三步"), LText("Sit up first, dangle your legs, then stand - staged rising prevents many light-headed spells.", "先坐起、再垂腿坐一会儿、最后站起——分步起身能避免很多起身发飘。", "先坐起、再垂腿坐一會兒、最後站起——分步起身能避免很多起身發飄。")),
  Tip("hydration", LText("Keep up your fluids", "注意补水", "注意補水"), LText("Dehydration worsens dizziness for many people; drink regularly, especially in hot weather or after sweating.", "脱水会让很多人更晕；天热或出汗后，记得规律喝水。", "脫水會讓很多人更暈；天熱或出汗後，記得規律喝水。")),
  Tip("alcohol_caffeine", LText("Alcohol and caffeine notes", "酒精和咖啡因值得记一笔", "酒精和咖啡因值得記一筆"), LText("Alcohol directly disturbs the balance organs, and caffeine affects some patients - note both as possible triggers.", "酒精会直接干扰平衡器官，咖啡因对部分人也有影响——发作前喝过，就记进诱因。", "酒精會直接干擾平衡器官，咖啡因對部分人也有影響——發作前喝過，就記進誘因。")),
  Tip("never_drive", LText("Never drive in an attack", "发作时绝不开车", "發作時絕不開車"), LText("If dizziness starts while driving, pull over safely and wait until fully recovered before driving again.", "开车时发作，先靠边停稳，等完全恢复后再开；发作没把握时不要开车。", "開車時發作，先靠邊停穩，等完全恢復後再開；發作沒把握時不要開車。")),
  Tip("bathroom_safety", LText("Make the bathroom fall-proof", "浴室要防滑", "浴室要防滑"), LText("Bathrooms are a common fall site: use handrails and non-slip mats, and avoid very hot showers.", "浴室是最容易跌倒的地方：装扶手、铺防滑垫，洗澡水不要太烫。", "浴室是最容易跌倒的地方：裝扶手、鋪防滑墊，洗澡水不要太燙。")),
  Tip("note_meds", LText("Note what you took", "把用药记下来", "把用藥記下來"), LText("After each attack, note any medicine you took and whether it helped - the pattern is useful at your visit.", "每次发作后记下吃过什么药、有没有缓解——这个规律对医生判断很有用。", "每次發作後記下吃過什麼藥、有沒有緩解——這個規律對醫生判斷很有用。")),
  Tip("tinnitus_log", LText("Log tinnitus changes", "耳鸣变化也要记", "耳鳴變化也要記"), LText("Note which ear rings and whether it gets louder or quieter around attacks - these details carry diagnostic clues.", "记下耳鸣在哪只耳朵、发作前后变强还是变弱——这些细节藏着诊断线索。", "記下耳鳴在哪隻耳朵、發作前後變強還是變弱——這些細節藏著診斷線索。")),
  Tip("bp_sugar", LText("Pressure and sugar can matter", "血压血糖也可能相关", "血壓血糖也可能相關"), LText("For some people dizziness tracks blood-pressure or blood-sugar swings; home readings next to the diary can help your doctor.", "有些人的头晕与血压、血糖波动同步；把家庭自测值和日记放一起，方便医生对照。", "有些人的頭暈與血壓、血糖波動同步；把家庭自測值和日記放一起，方便醫生對照。")),
  Tip("red_flags", LText("Know the red flags", "记住这些危险信号", "記住這些危險信號"), LText("Dizziness with weakness, slurred speech, double vision or a severe headache can signal stroke - emergency first, recording second.", "头晕伴肢体无力、说话不清、重影或剧烈头痛，可能是脑卒中信号——先急救，后录制。", "頭暈伴肢體無力、說話不清、重影或劇烈頭痛，可能是腦卒中信號——先急救，後錄製。")),
];

class Article {
  final String id;
  final LText title;
  final List<LText> paras;
  const Article(this.id, this.title, this.paras);
}

const rehabArticles = <Article>[
  Article("rehab_what", LText("What is vestibular rehabilitation?", "什么是前庭康复", "什麼是前庭康復"), [LText("Vestibular rehabilitation is exercise-based therapy for dizziness and balance problems. It does not use medicine: it trains the balance system itself, using graded head movements, eye exercises and balance practice.", "前庭康复是针对头晕和平衡问题的一种运动治疗。它不用药，而是直接训练平衡系统本身：分级的头部运动、眼部练习和平衡练习。", "前庭康復是針對頭暈和平衡問題的一種運動治療。它不用藥，而是直接訓練平衡系統本身：分級的頭部運動、眼部練習和平衡練習。"), LText("It works through three mechanisms: adaptation (the inner ear and brain re-tune how they respond to head movement), habituation (repeated gentle exposure makes provoking movements bother you less), and substitution (vision and body senses take over part of the balance work).", "它靠三种机制起作用：适应（内耳和大脑重新校准对头部运动的反应）、习服（对诱发动作反复温和暴露，敏感度逐渐下降）、替代（让视觉和身体感觉分担更多平衡工作）。", "它靠三種機制起作用：適應（內耳和大腦重新校準對頭部運動的反應）、習服（對誘發動作反覆溫和暴露，敏感度逐漸下降）、替代（讓視覺和身體感覺分擔更多平衡工作）。"), LText("It is commonly used for problems such as reduced function of one inner ear after vestibular neuritis, and as part of recovery after other balance disorders. It is not one fixed routine: a clinician assesses you first and selects exercises for your condition.", "它常用于前庭神经炎后单侧内耳功能减退等情况，也是其他平衡障碍康复的一部分。它不是一套固定动作：先由临床人员评估，再按病情选练习。", "它常用於前庭神經炎後單側內耳功能減退等情況，也是其他平衡障礙康復的一部分。它不是一套固定動作：先由臨床人員評估，再按病情選練習。"), LText("This section is education only. Whether rehabilitation suits you, and which exercises to do, needs an in-person assessment by your doctor or a vestibular therapist.", "本栏目仅为科普讲解。康复是否适合你、做哪些练习，需要医生或前庭治疗师当面评估后决定。", "本欄目僅為科普講解。康復是否適合你、做哪些練習，需要醫生或前庭治療師當面評估後決定。")]),
  Article("rehab_types", LText("Types of rehab exercises, explained", "常见康复练习类型（讲解）", "常見康復練習類型（講解）"), [LText("Gaze-stability exercises: you fix your eyes on a target while moving your head side to side or up and down. They train the vestibulo-ocular reflex so vision stays clear during head movement.", "注视稳定练习：眼睛盯住一个目标，同时左右或上下转头。它训练前庭眼反射，让转头时看东西不再模糊。", "注視穩定練習：眼睛盯住一個目標，同時左右或上下轉頭。它訓練前庭眼反射，讓轉頭時看東西不再模糊。"), LText("Habituation exercises: movements or positions that provoke mild dizziness are repeated in small doses, so the response gradually fades. The dose is deliberately kept mild.", "习服练习：把能轻微诱发头晕的动作或体位小剂量反复做，让反应慢慢变弱。剂量刻意保持轻微。", "習服練習：把能輕微誘發頭暈的動作或體位小劑量反覆做，讓反應慢慢變弱。劑量刻意保持輕微。"), LText("Balance and walking training: standing and walking tasks of increasing difficulty - different surfaces, head turns while walking, dual tasks - rebuild steady posture and gait.", "平衡与步行训练：难度渐进的站立和步行任务——不同地面、边走边转头、双任务练习——重建稳定的姿势和步态。", "平衡與步行訓練：難度漸進的站立和步行任務——不同地面、邊走邊轉頭、雙任務練習——重建穩定的姿勢和步態。"), LText("Canalith repositioning (for BPPV) is a hands-on procedure performed by a clinician, not a self-taught exercise; this app explains it but does not guide you through it.", "耳石复位（针对 BPPV）是临床人员当面操作的手法，不是自学动作；本应用只讲解，不带做。", "耳石復位（針對 BPPV）是臨床人員當面操作的手法，不是自學動作；本應用只講解，不帶做。")]),
  Article("rehab_safety", LText("Safety notes for rehab exercises", "做康复练习的安全须知", "做康復練習的安全須知"), [LText("Start only after an assessment. Exercises are chosen for a specific diagnosis; the wrong exercise can be useless or can worsen symptoms.", "先评估，再开始。练习是按具体诊断选的；选错了可能无效，甚至加重症状。", "先評估，再開始。練習是按具體診斷選的；選錯了可能無效，甚至加重症狀。"), LText("Mild, brief dizziness during exercises can be expected at the start, and progress is measured in weeks, not days. Stop and seek advice if symptoms are severe, keep escalating, or a session leaves you unwell for hours.", "开始阶段练习时出现轻微、短暂的头晕可以是预期内的，进步以周计而不是以天计。若症状剧烈、不断升级，或一次练习后数小时都不舒服，停下来并咨询医生。", "開始階段練習時出現輕微、短暫的頭暈可以是預期內的，進步以周計而不是以天計。若症狀劇烈、不斷升級，或一次練習後數小時都不舒服，停下來並諮詢醫生。"), LText("Practise where you cannot fall: near a wall or a sturdy chair, with someone nearby when starting out. Never practise while standing somewhere high or while driving.", "在不会跌倒的地方练：靠墙或扶着结实的椅子，刚开始时旁边有人。不要在高处练，更不要在开车时练。", "在不會跌倒的地方練：靠牆或扶著結實的椅子，剛開始時旁邊有人。不要在高處練，更不要在開車時練。"), LText("If new red-flag symptoms appear - weakness, slurred speech, double vision, severe headache, fainting - stop and seek medical care promptly.", "若出现新的危险情况——肢体无力、说话不清、重影、剧烈头痛、晕倒——立即停止并及时就医。", "若出現新的危險情況——肢體無力、說話不清、重影、劇烈頭痛、暈倒——立即停止並及時就醫。")]),
];

// Dizziness Handicap Inventory - RECORD ONLY in this app: answers and the
// total score are stored and may be attached to the visit report; the app
// does not interpret the score or show severity bands.
// Source: Jacobson GP, Newman CW. The development of the Dizziness Handicap Inventory. Arch Otolaryngol Head Neck Surg. 1990;116:424-427. English items transcribed from a published reproduction of the instrument (IVRT). Chinese items are a working translation by the app team, to be verified against the published validated Chinese version before release.
const dhiSubs = <String>["P", "E", "F", "P", "F", "F", "F", "P", "E", "E", "P", "F", "P", "F", "E", "F", "P", "E", "F", "E", "E", "E", "E", "F", "P"];
const dhiItems = <LText>[
  LText("Does looking up increase your problem?", "抬头向上看会加重你的问题吗？", "抬頭向上看會加重你的問題嗎？"),
  LText("Because of your problem, do you feel frustrated?", "因为这个问题，你感到沮丧吗？", "因為這個問題，你感到沮喪嗎？"),
  LText("Because of your problem, do you restrict your travel for business or recreation?", "因为这个问题，你会限制出差或外出游玩吗？", "因為這個問題，你會限制出差或外出遊玩嗎？"),
  LText("Does walking down the aisle of a supermarket increase your problem?", "沿着超市的货架通道走路会加重你的问题吗？", "沿著超市的貨架通道走路會加重你的問題嗎？"),
  LText("Because of your problem, do you have difficulty getting into or out of bed?", "因为这个问题，你上下床有困难吗？", "因為這個問題，你上下床有困難嗎？"),
  LText("Does your problem significantly restrict your participation in social activities, such as going out to dinner, going to the movies, dancing, or going to parties?", "这个问题明显限制你参加社交活动吗，比如外出吃饭、看电影、跳舞或参加聚会？", "這個問題明顯限制你參加社交活動嗎，比如外出吃飯、看電影、跳舞或參加聚會？"),
  LText("Because of your problem, do you have difficulty reading?", "因为这个问题，你阅读有困难吗？", "因為這個問題，你閱讀有困難嗎？"),
  LText("Does performing more ambitious activities like sports, dancing, household chores such as sweeping or putting dishes away increase your problem?", "做幅度较大的活动会加重你的问题吗，比如运动、跳舞、扫除或收拾碗盘等家务？", "做幅度較大的活動會加重你的問題嗎，比如運動、跳舞、掃除或收拾碗盤等家務？"),
  LText("Because of your problem, are you afraid to leave home without having someone with you?", "因为这个问题，你害怕没有人陪同就出门吗？", "因為這個問題，你害怕沒有人陪同就出門嗎？"),
  LText("Because of your problem, have you been embarrassed in front of others?", "因为这个问题，你在别人面前感到过尴尬吗？", "因為這個問題，你在別人面前感到過尷尬嗎？"),
  LText("Do quick movements of your head increase your problem?", "快速转头会加重你的问题吗？", "快速轉頭會加重你的問題嗎？"),
  LText("Because of your problem, do you avoid heights?", "因为这个问题，你会回避去高的地方吗？", "因為這個問題，你會迴避去高的地方嗎？"),
  LText("Does turning over in bed increase your problem?", "在床上翻身会加重你的问题吗？", "在床上翻身會加重你的問題嗎？"),
  LText("Because of your problem, is it difficult for you to do strenuous housework or yard work?", "因为这个问题，你做繁重的家务或院子里的活有困难吗？", "因為這個問題，你做繁重的家務或院子裡的活有困難嗎？"),
  LText("Because of your problem, are you afraid people may think you are intoxicated?", "因为这个问题，你担心别人以为你喝醉了吗？", "因為這個問題，你擔心別人以為你喝醉了嗎？"),
  LText("Because of your problem, is it difficult for you to go for a walk by yourself?", "因为这个问题，你独自散步有困难吗？", "因為這個問題，你獨自散步有困難嗎？"),
  LText("Does walking down a sidewalk increase your problem?", "沿着人行道走路会加重你的问题吗？", "沿著人行道走路會加重你的問題嗎？"),
  LText("Because of your problem, is it difficult for you to concentrate?", "因为这个问题，你难以集中注意力吗？", "因為這個問題，你難以集中注意力嗎？"),
  LText("Because of your problem, is it difficult for you to walk around your house in the dark?", "因为这个问题，你在黑暗中在家里走动有困难吗？", "因為這個問題，你在黑暗中在家裡走動有困難嗎？"),
  LText("Because of your problem, are you afraid to stay home alone?", "因为这个问题，你害怕独自待在家里吗？", "因為這個問題，你害怕獨自待在家裡嗎？"),
  LText("Because of your problem, do you feel handicapped?", "因为这个问题，你觉得自己有残障吗？", "因為這個問題，你覺得自己有殘障嗎？"),
  LText("Has your problem placed stress on your relationships with members of your family or friends?", "这个问题给你与家人或朋友的关系带来压力了吗？", "這個問題給你與家人或朋友的關係帶來壓力了嗎？"),
  LText("Because of your problem, are you depressed?", "因为这个问题，你感到抑郁吗？", "因為這個問題，你感到抑鬱嗎？"),
  LText("Does your problem interfere with your job or household responsibilities?", "这个问题影响你的工作或家务责任吗？", "這個問題影響你的工作或家務責任嗎？"),
  LText("Does bending over increase your problem?", "弯腰低头会加重你的问题吗？", "彎腰低頭會加重你的問題嗎？"),
];

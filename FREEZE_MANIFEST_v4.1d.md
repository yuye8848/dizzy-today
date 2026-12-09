# FREEZE MANIFEST — v4.1d promotion + closing supplementary (2026-12-03)

Two-way binding: this manifest lives OUTSIDE the git repo (the project root is not a git repo); the app-src commit below carries an annotated tag whose message records this manifest's own SHA-256. Verify both directions: tag message -> manifest hash, and manifest -> commit hashes.

Branch: `feat/v4-iteration` (app-src repo). Manuscript work paused; no manuscript files are part of this freeze.

## 1. Commits (app-src repo, local only — no push, no merge, no rebase)

- Commit 1: `62d539d547490513d76b9f3a0bd1d6d2bf1007f8` — "test(v4.1): archive historical diagnostic tests (Steps 2.5–5, Sprint 1–2)" — 8 files
- Commit 2: `47814b192b109c8e1acc679530459f4c62cea5ae` — "feat(v4.1): promote frozen v4.1d to production analyzeCapture; 9/9 regression passed, Step 3d metrics identical, negatives 0/66" — 4 files
- Tag (on Commit 2): `v4.1d-promoted-paper-freeze` (annotated; annotation records this manifest's SHA-256 — see the tag message, not this file, for the manifest's own hash, since a file cannot contain its own hash).

## 2. Key files — frozen core algorithm + promoted call site + extraction tooling

Core algorithm files are FROZEN (unchanged since the v4.1d commit 3e84b11). `iris_capture.dart` is the ONLY production-code change in this freeze (audited: 33 insertions, 3 deletions — call-site wiring only).

- `app-src/lib/iris_capture.dart`  
  `9ec039ebdafdfa607ff8c7f3a326db11fcac0588853a844f81538128f5dcdbc9`
- `app-src/lib/iris_waveform_v3.dart`  
  `056cb70a8c1ac107a4273d089d62f15530c603833d3fcf88c40de367272da4db`
- `app-src/lib/iris_waveform_v4.dart`  
  `db3b8e7a8c3d9f843427de411ae8c7bd182bdad3919177d30aad001fae7c660f`
- `app-src/lib/iris_waveform_v4_1.dart`  
  `c34a0238b99f6371adda8227e42027e8348d2c7ff6a905c061e5bb05f5967454`
- `replay/extract_frames.py`  
  `e38ed3daedb6766650bcb31a0988e0ab5a2791785d3738786e6c603c91551d85`
- `replay/extract_frames_closeup.py` (A6 close-up padding module, new file, offline replay tool)
  `2dee641a16d7ce9cec52f6756c3f437aa505371671ebd20aeb8401fb12a375d4`

## 3. Closing supplementary report + data (paper-final control table)

- `v4_iteration/backtest_2026-12-01/closing_supplementary_a6_2026-12-03.csv`  
  `ee8f372a148e33e789f1f2f5f1c65d5454d224d77f4a5d844e56217f7b4235e8`
- `v4_iteration/backtest_2026-12-01/closing_supplementary_a6_2026-12-03.md`  
  `f8540d5ce992f6a58adf1c83376998d5102c06a62c0553fb30da4b611a8bb8be`

## 4. Corrected Step 2 report (761 lines; RN01 A6 axis misattribution corrected 2026-12-03, banner + in-row annotation; original wording preserved)

- `v4_iteration/backtest_2026-12-01/sprint_step2_closeup_rescue_2026-12-03.md`  
  `e5143c039710c12f96e0f87b24c961ccc3b5c4a4f07c809cd27b339d289182db`

## 5. closing_supp_jsons/ — 56 files, recursive, sorted by relative path

- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.closeup.csv`  
  `a7efb751da694477c65fd2120b546521fd90d71048b03bde332fcea90abe945c`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.closeup.extract.json`  
  `070b3536c575d421cabe4ad78ed6ce9b87e6ff01e58e3fd40e0279416cb2e580`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.closeup.frames.json`  
  `1b948fddf447cf21322f0abadc17db8a415fb02f546b34a6d015f60e499ba843`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.default.csv`  
  `f586b679d13031f45bdfb9e28eec9ffabd50e34cc99261b590fe6d6238c54f3d`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.default.extract.json`  
  `e44e1955c45a9203e9c8c5c93dc8ee67e43cae7bd8cb327952cf47f515e023a1`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/CR-02.default.frames.json`  
  `59c8d5acc72c7dab0ea7d6b3c50f346088a21cd2356c96c56b6eca0cea7e5abb`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/RN02_VestibularNysFrenzelFace_MORAN.default.csv`  
  `9f732a99244ed96717488fadb3c1770811cbc307996b5cdfd0e53c777d055e7d`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/RN02_VestibularNysFrenzelFace_MORAN.default.extract.json`  
  `5a7cb0701079d63c167af7005f166f57595334fac5ed304296102725f81b9bf4`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/RN02_VestibularNysFrenzelFace_MORAN.default.frames.json`  
  `095f0af192e20387a9331a984aa65bdf98d339b0b4a0a8a48ebfdff5b2264ce7`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/_extract_meta_closeup.json`  
  `42a5047dd88f7cf7890e576b4bb4c5f2b7d19ecd0ea2e1c82dcc30c8c3f66190`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/closing_supp_detector_runs_a6.json`  
  `c117e3ab4af0bc0a8f2882754113dde004387e065c4bb3c4bec90c6daf1e5d95`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/extract_A6.log`  
  `df33913e14d019a6e931e13d8c823814bf81a0210da77693473696eceeffd981`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/fallback_summary.json`  
  `6e05da07fd3b72c1a65d8ab00b4145163cf1958347944b0334148f3ce114c90e`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/fallback_test.log`  
  `bdce97a90680a28e0f66fb0ed50bce265a9e99820b413ac35f845557a5cddb71`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/fidelity_closeup.log`  
  `30e10b89572caaa232a471b14d52ab35c280967a4049bb77de0994fc1cba9da2`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/flutter_closing_a6.log`  
  `7cdaaaa56dde7fb4da6c9fbf4cbd8b58f774bca952631530a4791e6dc7ae44dd`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/CR-05.A6_pad2_c_c05.audit.json`  
  `a649c80903105b8785ef9c7c23256c60d6afc1efb3e1babbd8ba31fd5fdb7867`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/CR-05.A6_pad2_c_c05.csv`  
  `62ff98f664409a834f53ff699b58ae9f91bd441775ce402e5d095ab10999c291`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/CR-05.A6_pad2_c_c05.extract.json`  
  `27bd386027756f1e5c18da2ff532bbf34849d0ebdb81d80e87ca2179eb58b7cd`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/CR-05.A6_pad2_c_c05.frames.json`  
  `3f7e3aa2dac6a90d02354f45858672c19b394eafb8a1202e89ed5d452c1b636e`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN02_VestibularNysFrenzelFace_MORAN.A6_pad2_c_c05.audit.json`  
  `7a33dbdf85c7902abcb23e72c1e481a7727a3c402188febc65e2430be0f15294`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN02_VestibularNysFrenzelFace_MORAN.A6_pad2_c_c05.csv`  
  `c1a7448be88b5dc41072f2d7aace0fca4192379c7f0f602b24478adcf51ebb1d`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN02_VestibularNysFrenzelFace_MORAN.A6_pad2_c_c05.extract.json`  
  `5b2f36362d2328a2a1898805008a21c68314952fba10c96e50378f18816ed0ed`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN02_VestibularNysFrenzelFace_MORAN.A6_pad2_c_c05.frames.json`  
  `d96955fc9d692b8adf001319b37dd6c24286b70d9c1765700c1fb0d702f33629`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN05_SquareWaveJerks_MORAN.A6_pad2_c_c05.audit.json`  
  `27b4aff2c5e68163588481c38ab88ed4b8f95a94ea42c6b81669c32365cd525a`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN05_SquareWaveJerks_MORAN.A6_pad2_c_c05.csv`  
  `4499f29ab40984ad20e1f1553e5f29559fffc3f9a6c97e56dd22c9b43c0463ba`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN05_SquareWaveJerks_MORAN.A6_pad2_c_c05.extract.json`  
  `405a852865810a9768ca97b77583adee827b22cbc5cc92a140be2764798cdfca`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN05_SquareWaveJerks_MORAN.A6_pad2_c_c05.frames.json`  
  `5fd1249161428d8d5c4e25181babe00f97b276d34ae9ae7cab8733e73f57d43c`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN06_ConvergenceRetractionNys_MORAN.A6_pad2_c_c05.audit.json`  
  `de5852e2d0f12cc0d51939706346747e8ddd24f98a5ff8fd5e7948052b9d7a32`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN06_ConvergenceRetractionNys_MORAN.A6_pad2_c_c05.csv`  
  `50e60daf13a2ec57c6d2498301a718684b5a76f3d659feb10d989b166a5eb20e`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN06_ConvergenceRetractionNys_MORAN.A6_pad2_c_c05.extract.json`  
  `b7694dd7c29affbf64581c3956b3e0cd2daa67fb8f80df1f73c23f35ebae3df7`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/RN06_ConvergenceRetractionNys_MORAN.A6_pad2_c_c05.frames.json`  
  `9a01b556505c0747195eefd96e831312fb7694fce62eb52ecb028d53d6d68e38`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/frames/_extract_meta_A6_pad2_c_c05.json`  
  `6d16cc316fac28c8eac2fdec110b8ba26847e891d3b0b3192c5a84ef45663199`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/CR05_A6_f1120_t56009ms.png`  
  `ccdb9f42f10a6c72aaf4c8639b245e04d0bb4cc65a74cb8db29646b63b2c4374`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/CR05_A6_f253_t12652ms.png`  
  `a3cb4134b99d1c9639b65102e0987429d7476225f317751e8edbf171407301d9`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/CR05_A6_f536_t26805ms.png`  
  `bb5fe1cf3692bfd59b6612a1c3446c2e2da8ae15fec5b9eda36033730c5536c1`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/CR05_A6_f591_t29555ms.png`  
  `7027ee0197c794e7467d107d8c3b5d367f4855c59ff7288b081f35895daeecf1`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/CR05_A6_f815_t40757ms.png`  
  `65461db66a2a913664fc2bbe1a73a7f3d348a180e639f9c23e9bc706d5b05ed6`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN02_A6_f247_t12353ms.png`  
  `6053330bf818be72f1069989831e42df13ba3794104f15474384cec02c3ca242`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN02_A6_f411_t20556ms.png`  
  `71ab047238b6d683f1ec5b66b8e6b54d8a787a08f673b4f6a1c2ca747a783396`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN02_A6_f575_t28758ms.png`  
  `b180c087cb6746e87d3e1a5cf0b05f46d5908c4dbf6b8b0cc8b4a43f5452c4ac`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN02_A6_f739_t36960ms.png`  
  `d0dd4f6aa5c5815065b498ae0479d8808d81c6ab2aded5a08e2ea4875996e251`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN02_A6_f84_t4201ms.png`  
  `6a35f48f240f66584a0de8e6104981088fdb611b533b6edcac0681797480c9c5`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN05_A6_f291_t14553ms.png`  
  `aa3bb1980c72da351884843de27d44c4315b391808a3700f1cce2797ba18dcb6`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN05_A6_f530_t26505ms.png`  
  `0e37eecdfc32e479d5585e48eaba7d23338d5a257e7a783113158aae0943fdcd`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN05_A6_f756_t37807ms.png`  
  `454ac0c0d366e473392096d66af92a941eb3ba895b5110742fc7009a859fe4f6`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN05_A6_f89_t4451ms.png`  
  `48ac84f8eb7567252f5711ccd15ff9732a08fb8e93d42f912ef249faeb21c8b8`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN05_A6_f965_t48259ms.png`  
  `062b0e4adb88c6c40bb7a078a87305ce445049cc1423392da5ef14c62e2845f9`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN06_A6_f0_t0ms.png`  
  `de37a0cf685e9426feda0eaca981afdfe9fffb9ac9f5c300d8aba8f16bd64208`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN06_A6_f229_t11455ms.png`  
  `975b936b58c90662ce03ec010d6791d90bed9bebf6c6b0d4335fa63497d71345`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN06_A6_f467_t23360ms.png`  
  `36c6571c3fa0ce09e798ffae78cae9e7eaddb6515c9076ea31101db7a1d1f8ca`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN06_A6_f701_t35065ms.png`  
  `8707ee9eda24bb0cab785a71aaa9c7332f813984fddaab32af92a08a4f30b373`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/overlays/RN06_A6_f932_t46619ms.png`  
  `6f7b446d2e9b1801c51b541685cb10e6c3503762ba0da2c46aba6c23a6a5bf54`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/rn01_a6_interval_diag.json`  
  `8b353b90bc866820b0fa3b4a264c130c0785256f0860913c8aa0b5c5c4444f0d`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/scripts/audit_frames.py`  
  `4523b6cb66334609790a4aa2ad7ed4e028743ddfdfda533cbdfdab6d6b516190`
- `v4_iteration/backtest_2026-12-01/closing_supp_jsons/scripts/extract_frames_padded.py`  
  `35cbcc16c2feb7a437d00c6ce5e7386f218fbb6b36f5d6d2e553212673031ca9`

## 6. closing_promotion_jsons/ — 10 files, sorted by relative path

- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/closing_promotion_out.log`  
  `3edd000a26ba86a4e8135876879e9e4247f30aa3db541dbc1c3f8b9a6b0d7e04`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_a6_reproduction.json`  
  `e7a3ce725aebe4152190e6ddaf01c4fcfc5e89874c4a322a7484f8680b08dd10`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg1_okn.json`  
  `a018a8a8197b2ef40042b35c24860097a30b2199142bd4b7add1ddb6793b3c39`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg2_device_negatives.json`  
  `1bab0e597a279408ef9311bc2dd7fbd317be8c9258b30f3f3d343e81c60265f5`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg3_step12.json`  
  `3fd768606d45aeadba82ee983ca8081b47b7f2cfdc8d70c9bfc1e2d818396bfb`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg4_polanco.json`  
  `1fef4563371626e180e91b48d45d10548c579ce94170f99e6fa72cfd55dd9db7`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg5_eye_frontend.json`  
  `abb1624ed4083943eb495f681894b34dafd9430022546e9d8e94d6f6ea83fa34`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg6_grid.json`  
  `38d4140fec14f0a26725c99d0768bdddd822e627637fade92d4d1a271ca6d57f`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_leg7_clinical.json`  
  `345e162bb3faf5bb54c74e3e4e7b556e464406466c2dd1042bd956e8a2ec727c`
- `v4_iteration/backtest_2026-12-01/closing_promotion_jsons/promo_negative_aggregate_0_66.json`  
  `bafde7ac848b13d244f6ac72cd951cd53f21f8da68bd5f3d101386dab6aa8d7a`

## 7. How to verify

```sh
sha256sum <file>   # compare against the value listed above
cd app-src && git log --oneline -4   # Commit 2, Commit 1, 3e84b11, 5426277
git show v4.1d-promoted-paper-freeze   # annotated tag; message carries this manifest SHA-256
```

Manifest generated 2026-12-03 (Asia/Shanghai) by fresh SHA-256 computation at manifest time; no hash value was reused from the pre-commit audit.

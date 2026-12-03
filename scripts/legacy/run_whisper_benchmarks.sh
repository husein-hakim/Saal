#!/bin/bash

AUDIO_DIR="../../benchmarks/test_audio"
RESULTS="../../benchmarks/results.txt"

MODELS=(
  "tiny.en:models/ggml-tiny.en.bin"
  "base.en:models/ggml-base.en.bin"
  "small.en:models/ggml-small.en.bin"
)

echo "Whisper Benchmark Results" > "$RESULTS"
echo "=========================" >> "$RESULTS"
echo "" >> "$RESULTS"

for model_entry in "${MODELS[@]}"
do
  MODEL_NAME="${model_entry%%:*}"
  MODEL_PATH="${model_entry##*:}"

  echo "Running model: $MODEL_NAME"
  echo "MODEL: $MODEL_NAME" >> "$RESULTS"
  echo "-------------------------" >> "$RESULTS"

  for audio in "$AUDIO_DIR"/*.wav
  do
    echo "Testing $audio"
    echo "" >> "$RESULTS"
    echo "FILE: $(basename "$audio")" >> "$RESULTS"

    /usr/bin/time -p ./build/bin/whisper-cli \
      -m "$MODEL_PATH" \
      -f "$audio" \
      -nt \
      2>> "$RESULTS" >> "$RESULTS"
  done

  echo "" >> "$RESULTS"
done

echo "Done. Results saved to benchmarks/results.txt"

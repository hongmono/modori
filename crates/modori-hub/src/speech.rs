//! Reads one sentence aloud with the "pulip" voice of PulipTTS.
//!
//! The hub makes the sound, so every app gets it without carrying the model. The
//! model is loaded for each sentence, which takes a few milliseconds and leaves
//! nothing in memory between them.
use crate::*;
use rten::{Model, ValueOrView};
use rten_tensor::NdTensor;
use rten_tensor::prelude::*;

mod korean;

const MODEL: &[u8] = include_bytes!("speech/pulip-tts-v1.0.0-int8.onnx");
const RATE: u32 = 24000;
/// The app sends a sentence, or a part of a long one.
const LONGEST: usize = 400;

/// A WAV file of the sentence and the pause after it.
pub fn wav(text: &str) -> Result<Vec<u8>> {
    check(text.chars().count() <= LONGEST, 413)?;
    let tokens = korean::tokens(text);
    check(!tokens.is_empty(), 422)?;
    let sound = trim(speak(tokens)?);
    check(!sound.is_empty(), 422)?;
    Ok(file(&sound))
}

fn speak(tokens: Vec<i32>) -> Result<Vec<f32>> {
    static ONE: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _one = ONE.lock().unwrap_or_else(|e| e.into_inner());
    let n = tokens.len();
    let model = Model::load_static_slice(MODEL)?;
    let one = |v: f32| NdTensor::from_data([1], vec![v]);
    let inputs: Vec<(_, ValueOrView)> = vec![
        (
            model.node_id("tokens")?,
            NdTensor::from_data([1, n], tokens).into(),
        ),
        (
            model.node_id("stress")?,
            NdTensor::from_data([1, n], vec![0i32; n]).into(),
        ),
        (
            model.node_id("voice")?,
            NdTensor::from_data([1], vec![0i32]).into(),
        ),
        (model.node_id("speed")?, one(1.).into()),
        (model.node_id("pitch_shift")?, one(0.).into()),
        (model.node_id("pitch_range")?, one(1.).into()),
    ];
    let mut out = model.run(inputs, &[model.node_id("audio")?], None)?;
    let sound: NdTensor<f32, 2> = out.remove(0).try_into()?;
    Ok(sound.to_vec())
}

/// Cuts the long silence that the model puts before and after a sentence.
fn trim(sound: Vec<f32>) -> Vec<f32> {
    let loud = |x: &f32| x.abs() >= 0.008;
    let Some(first) = sound.iter().position(loud) else {
        return vec![];
    };
    let last = sound.iter().rposition(loud).unwrap();
    let mut cut = sound[first.saturating_sub(600)..(last + 1320).min(sound.len())].to_vec();
    let fade = cut.len().min(192);
    for (i, x) in cut.iter_mut().rev().take(fade).enumerate() {
        *x *= i as f32 / fade as f32;
    }
    cut
}

fn file(sound: &[f32]) -> Vec<u8> {
    let pause = (RATE as f32 * 0.22) as usize;
    let size = (sound.len() + pause) as u32 * 2;
    let mut out = Vec::with_capacity(44 + size as usize);
    out.extend(b"RIFF");
    out.extend((36 + size).to_le_bytes());
    out.extend(b"WAVEfmt ");
    out.extend(16u32.to_le_bytes());
    // PCM, one channel.
    out.extend(1u16.to_le_bytes());
    out.extend(1u16.to_le_bytes());
    out.extend(RATE.to_le_bytes());
    out.extend((RATE * 2).to_le_bytes());
    out.extend(2u16.to_le_bytes());
    out.extend(16u16.to_le_bytes());
    out.extend(b"data");
    out.extend(size.to_le_bytes());
    let quiet = std::iter::repeat_n(&0f32, pause);
    for x in sound.iter().chain(quiet) {
        out.extend(((x.clamp(-1., 1.) * 32767.) as i16).to_le_bytes());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_sentence_becomes_a_wav_file() {
        let sound = wav("안녕하세요, 사용자님.").unwrap();
        assert_eq!(&sound[..4], b"RIFF");
        assert_eq!(
            u32::from_le_bytes(sound[40..44].try_into().unwrap()) as usize,
            sound.len() - 44
        );
        let seconds = (sound.len() - 44) as f32 / 2. / RATE as f32;
        assert!((1.0..4.0).contains(&seconds), "{seconds} s");
        let samples = sound[44..].as_chunks::<2>().0;
        let peak = samples
            .iter()
            .map(|b| i16::from_le_bytes(*b).unsigned_abs())
            .max()
            .unwrap();
        assert!(peak > 8000, "too quiet: {peak}");
    }

    #[test]
    fn nothing_to_read_is_refused() {
        assert!(wav("🙂 …").is_err());
        assert!(wav(&"가".repeat(LONGEST + 1)).is_err());
    }
}

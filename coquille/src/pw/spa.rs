//! SPA POD (binary format of PipeWire parameters) written and read BY HAND: ONE single copy for the whole shell
//! (merge of 28/11/2026: the old `pod.rs` of `son` and this `spa.rs` of the mixer both read `Props`).
//! - `Props` of a node: `props` (write, mixer) + `read_props` (read, mixer AND `son`); `channelVolumes`
//!   (array of floats), `volume` (lone float, old format) and `mute` (boolean).
//! - `EnumFormat` of the microphone: `format_audio_f32` (dictation capture).
//! - Cubic scale of pavucontrol/wpctl: `to_cursor`, `from_cursor`, `cursor_average`, `percent`.
//!
//! Format (spa/pod/pod.h): header { u32 body size, u32 type }, body padded to 8 bytes.
//! Object: body = { u32 object type, u32 id } then properties { u32 key, u32 flags, pod value }.
//! Array: body = header of ONE child { u32 size, u32 type } then the packed values.
//! Byte order: LITTLE-ENDIAN (x86_64 and aarch64, the fleet's only targets). ⚠️ Big-endian not handled.
//! 🛑 Constants READ in the installed headers (spa-0.2, PipeWire 1.6.12, values PRINTED by a C program
//! on 28/11/2026): do not guess. 🛑 A piece that needs another POD adds it HERE with its test, never a
//! 2e copie ailleurs.

pub const TYPE_BOOL: u32 = 2;
const TYPE_ID: u32 = 3;
const TYPE_INT: u32 = 4;
pub const TYPE_FLOAT: u32 = 6;
pub const TYPE_ARRAY: u32 = 13;
pub const TYPE_OBJECT: u32 = 15;
/// SPA_TYPE_OBJECT_Props (SPA_TYPE_OBJECT_START 0x40000 + 2).
pub const OBJECT_PROPS: u32 = 0x40002;
/// SPA_TYPE_OBJECT_Format.
const OBJECT_FORMAT: u32 = 0x40003;
/// SPA_PARAM_Props.
pub const PARAM_PROPS: u32 = 2;
/// SPA_PARAM_EnumFormat.
const PARAM_ENUM_FORMAT: u32 = 3;
/// SPA_PROP_volume (SPA_PROP_START_Audio 0x10000 + 3): single volume, old format (read, never written).
pub const PROP_VOLUME: u32 = 0x10003;
/// SPA_PROP_mute (0x10000 + 4).
pub const PROP_MUTE: u32 = 0x10004;
/// SPA_PROP_channelVolumes (0x10000 + 8).
pub const PROP_VOLUMES: u32 = 0x10008;
const FORMAT_MEDIA_TYPE: u32 = 1;
const FORMAT_MEDIA_SUBTYPE: u32 = 2;
const FORMAT_AUDIO_FORMAT: u32 = 0x10001;
const FORMAT_AUDIO_RATE: u32 = 0x10003;
const FORMAT_AUDIO_CHANNELS: u32 = 0x10004;
const MEDIA_TYPE_AUDIO: u32 = 1;
const MEDIA_SUBTYPE_RAW: u32 = 1;
/// `SPA_AUDIO_FORMAT_F32` on a little-endian machine (= F32_LE).
const AUDIO_FORMAT_F32: u32 = 0x11b;

fn u_32_the(o: &mut Vec<u8>, v: u32) {
    o.extend_from_slice(&v.to_le_bytes());
}

fn complete(o: &mut Vec<u8>) {
    while o.len() % 8 != 0 {
        o.push(0);
    }
}

/// `Props` object { channelVolumes?, mute? } ready for `pw_node_set_param(SPA_PARAM_Props)`.
pub fn props(volumes: Option<&[f32]>, mute: Option<bool>) -> Vec<u8> {
    let mut body = Vec::new();
    u_32_the(&mut body, OBJECT_PROPS);
    u_32_the(&mut body, PARAM_PROPS);
    if let Some(v) = volumes {
        u_32_the(&mut body, PROP_VOLUMES);
        u_32_the(&mut body, 0);
        u_32_the(&mut body, 8 + 4 * v.len() as u32);
        u_32_the(&mut body, TYPE_ARRAY);
        u_32_the(&mut body, 4);
        u_32_the(&mut body, TYPE_FLOAT);
        for x in v {
            body.extend_from_slice(&x.to_le_bytes());
        }
        complete(&mut body);
    }
    if let Some(m) = mute {
        u_32_the(&mut body, PROP_MUTE);
        u_32_the(&mut body, 0);
        u_32_the(&mut body, 4);
        u_32_the(&mut body, TYPE_BOOL);
        u_32_the(&mut body, m as u32);
        complete(&mut body);
    }
    let mut o = Vec::with_capacity(body.len() + 8);
    u_32_the(&mut o, body.len() as u32);
    u_32_the(&mut o, TYPE_OBJECT);
    o.extend_from_slice(&body);
    o
}

/// What a `Props` pod says about the volume. `None` = absent from the pod (nothing to change).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ReadProps {
    /// `channelVolumes`: one LINEAR volume per channel.
    pub volumes: Option<Vec<f32>>,
    /// `volume` : volume unique (ancien format ; `channelVolumes` prime toujours).
    pub volume: Option<f32>,
    pub mute: Option<bool>,
}

impl ReadProps {
    /// Overall linear volume: average of the channels if the pod carries some (non-empty), otherwise `volume`, otherwise `None`.
    pub fn average(&self) -> Option<f32> {
        match self.volumes.as_deref() {
            Some(v) if !v.is_empty() => Some(v.iter().sum::<f32>() / v.len() as f32),
            _ => self.volume,
        }
    }
}

fn read_u_32(o: &[u8], i: usize) -> Option<u32> {
    Some(u32::from_le_bytes(o.get(i..i + 4)?.try_into().ok()?))
}

/// Reads a `Props` pod. Refusal = `None`: truncated pod, body too short for an object, or of another type; never an
/// invented value, never a read outside the buffer (test `truncated_or_foreign_pod_refused_without_panic`).
pub fn read_props(o: &[u8]) -> Option<ReadProps> {
    let size = read_u_32(o, 0)? as usize;
    // 🛑 `size < 8` refused: an object has AT LEAST { object type, id } (taken from the old `pod.rs`).
    if read_u_32(o, 4)? != TYPE_OBJECT || size < 8 || o.len() < 8 + size || read_u_32(o, 8)? != OBJECT_PROPS {
        return None;
    }
    let end = 8 + size;
    let mut i = 16;
    let mut read = ReadProps::default();
    while i + 16 <= end {
        let key = read_u_32(o, i)?;
        let t = read_u_32(o, i + 8)? as usize;
        let genre = read_u_32(o, i + 12)?;
        let body = i + 16;
        if body + t > end {
            return None;
        }
        match (key, genre) {
            (PROP_MUTE, TYPE_BOOL) if t >= 4 => read.mute = Some(read_u_32(o, body)? != 0),
            (PROP_VOLUME, TYPE_FLOAT) if t >= 4 => read.volume = Some(f32::from_bits(read_u_32(o, body)?)),
            (PROP_VOLUMES, TYPE_ARRAY) if t >= 8 => {
                let size_child = read_u_32(o, body)? as usize;
                if read_u_32(o, body + 4)? == TYPE_FLOAT && size_child == 4 {
                    let n = (t - 8) / 4;
                    let v = (0..n).map(|k| read_u_32(o, body + 8 + 4 * k).map(f32::from_bits)).collect::<Option<Vec<f32>>>()?;
                    read.volumes = Some(v);
                }
            }
            _ => {}
        }
        i = body + t.div_ceil(8) * 8;
    }
    Some(read)
}

/// `EnumFormat` POD: raw audio, 32-bit float, `rate` Hz, `channels` channels. PipeWire converts and resamples
/// itself towards this format (the stream's adapter): no resampling on our side.
/// Same bytes as `spa_format_audio_raw_build` (headers 1.6.12), WITHOUT the `position` property (useless in mono):
/// test `audio_format_equals_official_constructor`.
pub fn format_audio_f32(rate: u32, channels: u32) -> Vec<u8> {
    let mut body = Vec::with_capacity(128);
    u_32_the(&mut body, OBJECT_FORMAT);
    u_32_the(&mut body, PARAM_ENUM_FORMAT);
    for (key, genre, value) in [
        (FORMAT_MEDIA_TYPE, TYPE_ID, MEDIA_TYPE_AUDIO),
        (FORMAT_MEDIA_SUBTYPE, TYPE_ID, MEDIA_SUBTYPE_RAW),
        (FORMAT_AUDIO_FORMAT, TYPE_ID, AUDIO_FORMAT_F32),
        (FORMAT_AUDIO_RATE, TYPE_INT, rate),
        (FORMAT_AUDIO_CHANNELS, TYPE_INT, channels),
    ] {
        u_32_the(&mut body, key);
        u_32_the(&mut body, 0); // drapeaux
        u_32_the(&mut body, 4);
        u_32_the(&mut body, genre);
        u_32_the(&mut body, value);
        complete(&mut body);
    }
    let mut pod = Vec::with_capacity(8 + body.len());
    u_32_the(&mut pod, body.len() as u32);
    u_32_the(&mut pod, TYPE_OBJECT);
    pod.extend_from_slice(&body);
    pod
}

/// LINEAR PipeWire volume (0..1) ⇒ slider position (0..1): cubic root, like pavucontrol and wpctl
/// (the ear hears logarithmically; a linear slider would put all the useful range in the first quarter).
pub fn to_cursor(linear: f32) -> f32 {
    linear.max(0.0).cbrt()
}

pub fn from_cursor(c: f32) -> f32 {
    let c = c.clamp(0.0, 1.0);
    c * c * c
}

/// Shown volume of a node: average of the channels, as a slider position.
pub fn cursor_average(volumes: &[f32]) -> f32 {
    if volumes.is_empty() {
        return 0.0;
    }
    to_cursor(volumes.iter().sum::<f32>() / volumes.len() as f32)
}

/// Linear volume ⇒ CUBIC percentage (scale of pavucontrol, pactl, wpctl and the old waybar).
pub fn percent(linear: f32) -> u32 {
    (to_cursor(linear) * 100.0).round() as u32
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Props POD as PipeWire sends it, properties in the given order (including lone `volume`, which `props` does not write).
    fn pod_raw(properties: &[(u32, u32, Vec<u8>)]) -> Vec<u8> {
        let mut body = Vec::new();
        u_32_the(&mut body, OBJECT_PROPS);
        u_32_the(&mut body, PARAM_PROPS);
        for (key, genre, value) in properties {
            u_32_the(&mut body, *key);
            u_32_the(&mut body, 0);
            u_32_the(&mut body, value.len() as u32);
            u_32_the(&mut body, *genre);
            body.extend_from_slice(value);
            complete(&mut body);
        }
        let mut pod = Vec::new();
        u_32_the(&mut pod, body.len() as u32);
        u_32_the(&mut pod, TYPE_OBJECT);
        pod.extend_from_slice(&body);
        pod
    }

    #[test]
    fn volumes_and_mute_round_trip() {
        for (v, m) in [(Some(vec![0.5f32, 0.25]), Some(true)), (Some(vec![1.0; 3]), None), (None, Some(false)), (None, None)] {
            let o = props(v.as_deref(), m);
            assert_eq!(o.len() % 8, 0, "pod padded to 8 bytes");
            assert_eq!(read_props(&o), Some(ReadProps { volumes: v, volume: None, mute: m }));
        }
    }

    #[test]
    fn exact_mute_bytes() {
        // { taille 32, Object } { Props, Props } { mute, 0, { 4, Bool } 1, pad }
        let o = props(None, Some(true));
        let words: Vec<u32> = o.chunks(4).map(|c| u32::from_le_bytes(c.try_into().unwrap())).collect();
        assert_eq!(words, [32, 15, 0x40002, 2, 0x10004, 0, 4, 2, 1, 0]);
    }

    /// Taken from the old `pod.rs`: `channelVolumes` wins over `volume`, lone `volume` is read, odd channel padded.
    #[test]
    fn volume_alone_and_channels_first() {
        let channels = |v: &[f32]| {
            let mut a = 4u32.to_le_bytes().to_vec();
            a.extend_from_slice(&TYPE_FLOAT.to_le_bytes());
            v.iter().for_each(|x| a.extend_from_slice(&x.to_le_bytes()));
            a
        };
        let p = pod_raw(&[(PROP_VOLUME, TYPE_FLOAT, 1.0f32.to_le_bytes().to_vec()), (PROP_MUTE, TYPE_BOOL, 1u32.to_le_bytes().to_vec()), (PROP_VOLUMES, TYPE_ARRAY, channels(&[0.125, 0.125]))]);
        let read = read_props(&p).unwrap();
        assert_eq!((read.average(), read.mute), (Some(0.125), Some(true)), "channelVolumes wins over volume");
        let p = pod_raw(&[(PROP_VOLUME, TYPE_FLOAT, 0.5f32.to_le_bytes().to_vec()), (PROP_MUTE, TYPE_BOOL, 0u32.to_le_bytes().to_vec())]);
        assert_eq!(read_props(&p).map(|l| (l.average(), l.mute)), Some((Some(0.5), Some(false))));
        let p = pod_raw(&[(PROP_VOLUMES, TYPE_ARRAY, channels(&[1.0, 0.0, 0.5]))]);
        assert_eq!(read_props(&p).and_then(|l| l.average()), Some(0.5));
        let p = pod_raw(&[(PROP_VOLUMES, TYPE_ARRAY, channels(&[])), (PROP_VOLUME, TYPE_FLOAT, 0.25f32.to_le_bytes().to_vec())]);
        assert_eq!(read_props(&p).and_then(|l| l.average()), Some(0.25), "empty array: the lone volume counts");
        assert_eq!(ReadProps::default().average(), None);
    }

    #[test]
    fn truncated_or_foreign_pod_refused_without_panic() {
        assert_eq!(read_props(&[1, 2, 3]), None);
        let p = props(Some(&[0.5]), Some(true));
        for n in 0..p.len() {
            let _ = read_props(&p[..n]); // never a panic, whatever the cut
        }
        assert_eq!(read_props(&p[..p.len() - 1]), None, "truncated");
        let mut o = props(None, Some(true));
        o[4] = 14; // Struct type: not an object
        assert_eq!(read_props(&o), None);
        let mut other = p.clone();
        other[8..12].copy_from_slice(&0x40003u32.to_le_bytes()); // not a Props object
        assert_eq!(read_props(&other), None);
        // Body announced at 4 bytes (less than an object): refused, even if the buffer holds more.
        let mut short = props(None, None);
        short[0..4].copy_from_slice(&4u32.to_le_bytes());
        assert_eq!(read_props(&short), None);
    }

    #[test]
    fn curve_cubic() {
        assert!((to_cursor(0.125) - 0.5).abs() < 1e-6);
        assert!((from_cursor(0.5) - 0.125).abs() < 1e-6);
        assert_eq!(from_cursor(2.0), 1.0);
        assert_eq!(from_cursor(-1.0), 0.0);
        assert!((cursor_average(&[0.125, 0.125]) - 0.5).abs() < 1e-6);
        assert_eq!(cursor_average(&[]), 0.0);
        assert_eq!(percent(0.125), 50);
        assert_eq!(percent(1.0), 100);
        assert_eq!(percent(0.0), 0);
        assert_eq!(percent(-1.0), 0);
    }

    /// Bytes produced by `spa_format_audio_raw_build(F32, 16000, 1)` (PipeWire 1.6.12, C program of 28/11/2026),
    /// `position` property (32 bytes, 0x10005) removed and header size corrected (0xa0 - 0x20 = 0x80).
    #[test]
    fn audio_format_equals_official_constructor() {
        let official: [u8; 136] = [
            0x80, 0, 0, 0, 0x0f, 0, 0, 0, 0x03, 0, 0x04, 0, 0x03, 0, 0, 0, //
            0x01, 0, 0, 0, 0, 0, 0, 0, 0x04, 0, 0, 0, 0x03, 0, 0, 0, 0x01, 0, 0, 0, 0, 0, 0, 0, //
            0x02, 0, 0, 0, 0, 0, 0, 0, 0x04, 0, 0, 0, 0x03, 0, 0, 0, 0x01, 0, 0, 0, 0, 0, 0, 0, //
            0x01, 0, 0x01, 0, 0, 0, 0, 0, 0x04, 0, 0, 0, 0x03, 0, 0, 0, 0x1b, 0x01, 0, 0, 0, 0, 0, 0, //
            0x03, 0, 0x01, 0, 0, 0, 0, 0, 0x04, 0, 0, 0, 0x04, 0, 0, 0, 0x80, 0x3e, 0, 0, 0, 0, 0, 0, //
            0x04, 0, 0x01, 0, 0, 0, 0, 0, 0x04, 0, 0, 0, 0x04, 0, 0, 0, 0x01, 0, 0, 0, 0, 0, 0, 0,
        ];
        assert_eq!(format_audio_f32(16_000, 1), official.to_vec());
    }
}

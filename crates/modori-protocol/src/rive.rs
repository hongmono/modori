//! The hub and the app refuse the same Rive files. The renderer trusts its input:
//! a file cut off between two objects crashes the process instead of failing,
//! so nothing reaches it before this check.
use std::collections::HashMap;

pub const LIMIT: usize = 4 << 20;
const BROKEN: &str = "icon broken";
const EXTERNAL: &str = "icon has external file";
type Result<T> = std::result::Result<T, &'static str>;

// Property types known to the Rive runtime the app ships (rive_native 0.1.11,
// CoreRegistry::propertyFieldId). Files list only newer keys in their header.
// Order: unsigned integer, length-prefixed bytes, 32-bit float, 32-bit color.
const RIVE_FIELDS: [&str; 4] = [
    "5 23 32 40-41 48-51 53 56-57 59-62 67-69 92-95 102-103 110-113 117 119-122 125 128-129 141 \
     149 151-152 155-156 158 160 164-165 167-168 171 173-175 178-181 188-198 201 204 206 \
     224-225 227-228 236-238 240 245 249 272 279 281 284 287 289 296 298 301-302 312-313 316 \
     320 325-326 333 335 349-350 356-357 364-365 376-378 389 392-393 399-400 405 408 494 \
     536-538 541 549-550 554 560 566 574 577 583 586-587 589-591 593 596-599 604-632 634 637 \
     639 647 650 653 655-656 660 665-669 672-673 676 679 682-683 685-687 689 691 693 703 705 \
     708-709 713-715 722 724-727 731 734 743 745-748 752 757-758 764-765 770 775-776 778-779 \
     782 800 814 816 823-824 835 846 848 850-851 858 870 872-876 887 891-893 895 912 914 \
     921-922 930-932 934-935 952 956-957 962 965-966 971-974 977 979-982 986-988 1010-1011 \
     1014-1015 1018-1022 1025-1026 1033 1045-1050 1059 1061-1062 1064 1068",
    "4 55 138 203 212 223 246 248 268 280 359 362 557 561 572 578-579 582 588 635 654 662 711 \
     744 766 817 866 868 871 911 920 926 963 983-985",
    "7-18 20-21 24-26 31 33-35 39 42 46-47 58 63-66 70 79-87 89-91 96-101 104-109 114-116 \
     123-124 126-127 140 157 161-163 166 172 177 182-187 199-200 202 207-208 215-216 229 239 \
     243 274 285-286 288 292 297 299-300 303-308 317-319 321-324 327-332 334 336-340 363 \
     366-367 370-373 380-381 390 406-407 498-519 523-524 530 575 592 636 640-645 652 663-664 \
     675 681 690 692 697-700 706-707 716-719 728-730 749-751 756 759-763 777 781 783-786 \
     806-811 818 859-860 864-865 888-889 894 907-908 975-976 1023-1024 1029 1040-1041 1057-1058 \
     1063 1065-1067",
    "37-38 88 555 638 651 836",
];

// Properties that point at another component of the same artboard.
const REFERENCES: [u64; 5] = [5, 92, 95, 119, 173];

struct Reader<'a> {
    data: &'a [u8],
    at: usize,
}
impl<'a> Reader<'a> {
    fn take(&mut self, len: usize) -> Result<&'a [u8]> {
        let end = self.at.checked_add(len).ok_or(BROKEN)?;
        let bytes = self.data.get(self.at..end).ok_or(BROKEN)?;
        self.at = end;
        Ok(bytes)
    }
    fn uint(&mut self) -> Result<u64> {
        let mut value = 0;
        for shift in (0..64).step_by(7) {
            let byte = self.take(1)?[0];
            value |= u64::from(byte & 127) << shift;
            if byte < 128 {
                return Ok(value);
            }
        }
        Err(BROKEN)
    }
}

/// Walks every object and returns the embedded images, still encoded. Nothing in
/// an icon may point outside the file, run a script or play a sound.
pub fn check(data: &[u8]) -> Result<Vec<&[u8]>> {
    if data.len() > LIMIT {
        return Err("icon too large");
    }
    if !data.starts_with(b"RIVE") {
        return Err("icon unsupported");
    }
    let mut r = Reader { data, at: 4 };
    if r.uint()? != 7 {
        return Err("icon unsupported");
    }
    r.uint()?;
    r.uint()?;
    let mut keys = vec![];
    loop {
        match r.uint()? {
            0 => break,
            key => keys.push(key),
        }
    }
    let mut types = HashMap::new();
    for group in keys.chunks(4) {
        let bits = r
            .take(4)?
            .iter()
            .rev()
            .fold(0u32, |n, b| n << 8 | u32::from(*b));
        for (i, key) in group.iter().enumerate() {
            types.insert(*key, (bits >> (2 * i) & 3) as usize);
        }
    }
    for (kind, ranges) in RIVE_FIELDS.iter().enumerate() {
        for range in ranges.split(' ') {
            let (from, to) = range.split_once('-').unwrap_or((range, range));
            let number = |s: &str| s.parse::<u64>().expect("field table");
            for key in number(from)..=number(to) {
                types.insert(key, kind);
            }
        }
    }
    let mut images = vec![];
    let mut artboards = 0;
    // Objects of the current artboard, and the highest one referred to.
    let (mut objects, mut farthest) = (0, 0);
    // The asset whose embedded contents must come next.
    let mut pending = None;
    while r.at < data.len() {
        let object = r.uint()?;
        if object == 1 {
            if farthest > objects {
                return Err(BROKEN);
            }
            artboards += 1;
            (objects, farthest) = (0, 0);
        }
        objects += 1;
        let mut contents: &[u8] = &[];
        loop {
            let key = r.uint()?;
            if key == 0 {
                break;
            }
            match types.get(&key).ok_or(BROKEN)? {
                0 => {
                    let value = r.uint()?;
                    if artboards > 0 && REFERENCES.contains(&key) && value != u64::from(u32::MAX) {
                        farthest = farthest.max(value.saturating_add(1));
                    }
                }
                1 => {
                    let len = r.uint()?;
                    let bytes = r.take(usize::try_from(len).map_err(|_| BROKEN)?)?;
                    if object == 106 && key == 212 {
                        contents = bytes;
                    }
                }
                _ => {
                    r.take(4)?;
                }
            }
        }
        match object {
            // Scripts, shaders and every object that runs one.
            529 | 970 | 603 | 611 | 612 | 618 | 621 | 626 | 627 | 629 | 631 | 637 | 640 | 646
            | 647 | 972 => return Err("icon has script"),
            406 => return Err("icon has sound"),
            105 | 141 | 649 if pending.is_some() => return Err(EXTERNAL),
            105 | 141 | 649 => pending = Some(object),
            106 if !contents.is_empty() => {
                if pending == Some(105) {
                    images.push(contents);
                }
                pending = None;
            }
            _ => (),
        }
    }
    if pending.is_some() {
        Err(EXTERNAL)
    } else if artboards == 0 || farthest > objects {
        Err(BROKEN)
    } else {
        Ok(images)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const CHARACTER: &[u8] = include_bytes!("../../../app/assets/character/character.riv");

    #[test]
    fn accepts_a_real_file_and_refuses_one_cut_inside_or_between_objects() {
        assert!(check(CHARACTER).is_ok());
        assert_eq!(check(&CHARACTER[..CHARACTER.len() - 1]), Err(BROKEN));
        // Header, artboard, then a node whose parent is missing.
        let file = |tail: &[u8]| [b"RIVE\x07\x00\x00\x00\x01\x00", tail].concat();
        assert!(check(&file(b"")).is_ok());
        assert!(check(&file(b"\x02\x05\x00\x00")).is_ok());
        assert_eq!(check(&file(b"\x02\x05\x09\x00")), Err(BROKEN));
    }
}

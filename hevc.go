package main

import (
	"encoding/binary"
	"io"
)

// An alternate, seekable view of an HEVC MP4. Only change the sample entry
// and the array completeness flags in hvcC. Never rewrite mdat or the source
// file. Each HTTP byte range sees the same bytes as a full GET.
type hvc1View struct {
	io.ReaderAt
	tag    int64
	config int64
	data   []byte
}

func (v *hvc1View) ReadAt(p []byte, off int64) (int, error) {
	n, err := v.ReaderAt.ReadAt(p, off)
	overlay := func(at int64, b []byte) {
		start := max(off, at)
		if start < min(off+int64(n), at+int64(len(b))) {
			copy(p[start-off:n], b[start-at:])
		}
	}
	overlay(v.tag, []byte("hvc1"))
	overlay(v.config, v.data)
	return n, err
}

// Follow only the video sample description path. Skipping by box size works
// with a trailing moov and 64-bit mdat, without reading the video payload.
func hevcView(file io.ReaderAt, size int64) (*hvc1View, bool) {
	path := [...]string{"moov", "trak", "mdia", "minf", "stbl", "stsd", "hev1", "hvcC"}
	var header [16]byte
	remaining := 4096 // bound work for malformed files with many tiny boxes
	var find func(int, int64, int64, int64) *hvc1View
	find = func(depth int, pos, end, tag int64) *hvc1View {
		for end-pos >= 8 && remaining > 0 {
			remaining--
			if _, err := file.ReadAt(header[:8], pos); err != nil {
				return nil
			}
			match := string(header[4:8]) == path[depth]
			length := int64(binary.BigEndian.Uint32(header[:4]))
			start := pos + 8
			switch length {
			case 0:
				length = end - pos
			case 1:
				if end-start < 8 {
					return nil
				}
				if _, err := file.ReadAt(header[8:], start); err != nil {
					return nil
				}
				length = int64(binary.BigEndian.Uint64(header[8:]))
				start += 8
			}
			if length < start-pos || length > end-pos {
				return nil
			}
			next := pos + length
			if match {
				switch path[depth] {
				case "stsd":
					start += 8 // FullBox version/flags and entry_count
				case "hev1":
					tag = pos + 4
					start += 78 // VisualSampleEntry fields
				case "hvcC":
					if next-start < 23 || next-start > 1<<20 {
						return nil
					}
					data := make([]byte, next-start)
					if _, err := file.ReadAt(data, start); err != nil || !completeHEVCConfig(data) {
						return nil
					}
					return &hvc1View{file, tag, start, data}
				}
				if v := find(depth+1, start, next, tag); v != nil {
					return v
				}
			}
			pos = next
		}
		return nil
	}
	v := find(0, 0, size, 0)
	return v, v != nil
}

// hvc1 needs the VPS, SPS and PPS in the sample description. Refuse to
// advertise it when the decoder would need parameter sets from the stream.
func completeHEVCConfig(data []byte) bool {
	if len(data) < 23 || data[0] != 1 {
		return false
	}
	var found byte
	arrays := data[22]
	data = data[23:]
	for range arrays {
		if len(data) < 3 {
			return false
		}
		kind := data[0] & 0x3f
		count := binary.BigEndian.Uint16(data[1:3])
		if kind >= 32 && kind <= 34 && count > 0 {
			data[0] |= 0x80 // array_completeness
			found |= 1 << (kind - 32)
		}
		data = data[3:]
		for range count {
			if len(data) < 2 {
				return false
			}
			n := int(binary.BigEndian.Uint16(data[:2]))
			if n < 2 || n > len(data)-2 || (data[2]>>1)&0x3f != kind {
				return false
			}
			data = data[n+2:]
		}
	}
	return found == 7 && len(data) == 0
}

mod engines;
mod mem;

use std::path::{Path, PathBuf};
use std::process::Command;

use engines::{run_engine_benchmark, BenchReport};

const ALL_ENGINES: &[&str] = &["wasmtime-14", "wasmi-0.31", "wasmi-2", "native"];
const DEFAULT_MB: usize = 10;
const DEFAULT_CHUNK_SIZE: usize = 65536;

fn default_wasm_path() -> PathBuf {
    let cwd_candidate = PathBuf::from("cartridges/audio/spotify/playplay.wasm");
    if cwd_candidate.exists() {
        return cwd_candidate;
    }
    let manifest_candidate = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../cartridges/audio/spotify/playplay.wasm");
    if manifest_candidate.exists() {
        return manifest_candidate;
    }
    cwd_candidate
}

fn mb(bytes: u64) -> f64 {
    bytes as f64 / (1024.0 * 1024.0)
}

fn print_pretty(r: &BenchReport) {
    println!("Engine: {}", r.engine);
    println!(
        "  Compile: {:.1} ms | Instantiate: {:.1} ms | Cold init: {:.1} ms | Warm init: {:.1} ms",
        r.compile_ms, r.instantiate_ms, r.cold_init_ms, r.warm_init_ms
    );
    println!(
        "  Decrypt ({:.1} MiB @ {} KiB chunks): {:.1} ms ({:.2} MB/s) | Avg 64 KiB seek: {:.2} ms",
        mb(r.total_bytes as u64),
        r.chunk_size / 1024,
        r.decrypt_ms,
        r.throughput_mb_s,
        r.seek_avg_ms
    );
    println!(
        "  Memory RSS  — base: {:.1} MB | compiled: {:.1} MB | inst: {:.1} MB | cold_init: {:.1} MB | decrypted: {:.1} MB | dropped: {:.1} MB | peak: {:.1} MB",
        r.mem_baseline.rss_mb(),
        r.mem_after_compile.rss_mb(),
        r.mem_after_instantiate.rss_mb(),
        r.mem_after_cold_init.rss_mb(),
        r.mem_after_decrypt.rss_mb(),
        r.mem_after_drop.rss_mb(),
        mb(r.mem_peak_rss_bytes),
    );
    println!(
        "  Memory Priv — base: {:.1} MB | compiled: {:.1} MB | inst: {:.1} MB | cold_init: {:.1} MB | decrypted: {:.1} MB | dropped: {:.1} MB",
        r.mem_baseline.private_mb(),
        r.mem_after_compile.private_mb(),
        r.mem_after_instantiate.private_mb(),
        r.mem_after_cold_init.private_mb(),
        r.mem_after_decrypt.private_mb(),
        r.mem_after_drop.private_mb(),
    );
}

fn print_tables(reports: &[BenchReport]) {
    let total_mb = reports
        .first()
        .map(|r| r.total_bytes as f64 / (1024.0 * 1024.0))
        .unwrap_or(DEFAULT_MB as f64);
    let chunk_kb = reports
        .first()
        .map(|r| r.chunk_size / 1024)
        .unwrap_or(DEFAULT_CHUNK_SIZE / 1024);

    println!();
    println!(
        "=== PlayPlay Cipher Benchmark ({:.0} MiB stream, {} KiB chunks, isolated processes) ===",
        total_mb, chunk_kb
    );
    println!();
    println!("Speed:");
    println!(
        "| {:<12} | {:>10} | {:>8} | {:>10} | {:>10} | {:>10} | {:>10} | {:>9} |",
        "Engine", "Compile", "Inst.", "Cold Init", "Warm Init", "Decrypt", "Speed", "Seek Avg"
    );
    println!(
        "|{:-<14}|{:-<12}|{:-<10}|{:-<12}|{:-<12}|{:-<12}|{:-<12}|{:-<11}|",
        "", "", "", "", "", "", "", ""
    );
    for r in reports {
        println!(
            "| {:<12} | {:>7.1} ms | {:>5.1} ms | {:>7.1} ms | {:>7.1} ms | {:>7.1} ms | {:>5.2} MB/s | {:>6.2} ms |",
            r.engine,
            r.compile_ms,
            r.instantiate_ms,
            r.cold_init_ms,
            r.warm_init_ms,
            r.decrypt_ms,
            r.throughput_mb_s,
            r.seek_avg_ms,
        );
    }

    println!();
    println!("Memory (MB — Working Set / RSS):");
    println!(
        "| {:<12} | {:>7} | {:>8} | {:>8} | {:>9} | {:>9} | {:>8} | {:>8} | {:>10} |",
        "Engine", "Base", "Compiled", "Inst.", "Cold Init", "Decrypted", "Dropped", "Peak RSS", "Net Delta"
    );
    println!(
        "|{:-<14}|{:-<9}|{:-<10}|{:-<10}|{:-<11}|{:-<11}|{:-<10}|{:-<10}|{:-<12}|",
        "", "", "", "", "", "", "", "", ""
    );
    for r in reports {
        let delta = r.mem_after_decrypt.rss_mb() - r.mem_baseline.rss_mb();
        println!(
            "| {:<12} | {:>7.1} | {:>8.1} | {:>8.1} | {:>9.1} | {:>9.1} | {:>8.1} | {:>8.1} | {:>+10.1} |",
            r.engine,
            r.mem_baseline.rss_mb(),
            r.mem_after_compile.rss_mb(),
            r.mem_after_instantiate.rss_mb(),
            r.mem_after_cold_init.rss_mb(),
            r.mem_after_decrypt.rss_mb(),
            r.mem_after_drop.rss_mb(),
            mb(r.mem_peak_rss_bytes),
            delta,
        );
    }

    println!();
    println!("Memory (MB — Private Commit):");
    println!(
        "| {:<12} | {:>7} | {:>8} | {:>8} | {:>9} | {:>9} | {:>8} | {:>10} |",
        "Engine", "Base", "Compiled", "Inst.", "Cold Init", "Decrypted", "Dropped", "Net Delta"
    );
    println!(
        "|{:-<14}|{:-<9}|{:-<10}|{:-<10}|{:-<11}|{:-<11}|{:-<10}|{:-<12}|",
        "", "", "", "", "", "", "", ""
    );
    for r in reports {
        let delta = r.mem_after_decrypt.private_mb() - r.mem_baseline.private_mb();
        println!(
            "| {:<12} | {:>7.1} | {:>8.1} | {:>8.1} | {:>9.1} | {:>9.1} | {:>8.1} | {:>+10.1} |",
            r.engine,
            r.mem_baseline.private_mb(),
            r.mem_after_compile.private_mb(),
            r.mem_after_instantiate.private_mb(),
            r.mem_after_cold_init.private_mb(),
            r.mem_after_decrypt.private_mb(),
            r.mem_after_drop.private_mb(),
            delta,
        );
    }

    println!();
    println!("Real-time headroom (vs 320 kbps Ogg ~0.04 MB/s, 16-bit FLAC ~1.00 MB/s):");
    for r in reports {
        println!(
            "  - {:<12}: {:>6.1}x Ogg 320 kbps | {:>5.1}x FLAC (~1 MB/s)",
            r.engine,
            r.throughput_mb_s / 0.04,
            r.throughput_mb_s / 1.0,
        );
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let mut run_engine: Option<String> = None;
    let mut wasm_path = default_wasm_path();
    let mut total_mb = DEFAULT_MB;
    let mut chunk_size = DEFAULT_CHUNK_SIZE;
    let mut pretty = false;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--run" => {
                i += 1;
                run_engine = Some(args.get(i).cloned().expect("--run requires an engine name"));
            }
            "--wasm" => {
                i += 1;
                wasm_path = PathBuf::from(args.get(i).expect("--wasm requires a path"));
            }
            "--mb" => {
                i += 1;
                total_mb = args
                    .get(i)
                    .expect("--mb requires a number")
                    .parse::<usize>()
                    .expect("invalid --mb value");
            }
            "--chunk" => {
                i += 1;
                chunk_size = args
                    .get(i)
                    .expect("--chunk requires a byte count")
                    .parse::<usize>()
                    .expect("invalid --chunk value");
            }
            "--pretty" => pretty = true,
            "--compare" => {}
            other => {
                eprintln!("Unknown argument: {other}");
                eprintln!("Usage: wasm_bench [--compare | --run <engine>] [--wasm <path>] [--mb <N>] [--chunk <bytes>] [--pretty]");
                std::process::exit(2);
            }
        }
        i += 1;
    }

    if let Some(engine) = run_engine {
        match run_engine_benchmark(&engine, &wasm_path, total_mb * 1024 * 1024, chunk_size) {
            Ok(report) => {
                if pretty {
                    print_pretty(&report);
                } else {
                    println!("{}", report.to_kv_line());
                }
            }
            Err(e) => {
                eprintln!("ERROR ({engine}): {e}");
                std::process::exit(1);
            }
        }
        return;
    }

    // --compare mode: spawn each engine in its own clean OS process.
    let exe = std::env::current_exe().expect("failed to determine current executable path");
    if !wasm_path.exists() {
        eprintln!(
            "playplay.wasm not found at {}. Pass --wasm <path>.",
            wasm_path.display()
        );
        std::process::exit(1);
    }
    let wasm_size = std::fs::metadata(&wasm_path).map(|m| m.len()).unwrap_or(0);
    println!(
        "Target module: {} ({:.2} MB)",
        wasm_path.display(),
        wasm_size as f64 / (1024.0 * 1024.0)
    );

    let mut reports = Vec::new();
    for engine in ALL_ENGINES {
        eprintln!("Running isolated benchmark for {engine}...");
        let output = Command::new(&exe)
            .args([
                "--run",
                engine,
                "--wasm",
                wasm_path.to_str().expect("utf8 path"),
                "--mb",
                &total_mb.to_string(),
                "--chunk",
                &chunk_size.to_string(),
            ])
            .output()
            .unwrap_or_else(|e| panic!("failed to spawn child for {engine}: {e}"));
        if !output.status.success() {
            let stderr = String::from_utf8_lossy(&output.stderr);
            eprintln!("Child failed for {engine}:\n{stderr}");
            std::process::exit(1);
        }
        let stdout = String::from_utf8_lossy(&output.stdout);
        let line = stdout
            .lines()
            .rev()
            .find(|l| l.starts_with("engine="))
            .unwrap_or_else(|| panic!("no report line from {engine}, stdout: {stdout}"));
        let report = BenchReport::from_kv_line(line)
            .unwrap_or_else(|e| panic!("failed to parse report from {engine}: {e}"));
        reports.push(report);
    }

    print_tables(&reports);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_engines_match_reference_vector() {
        let wasm_path = default_wasm_path();
        assert!(
            wasm_path.exists(),
            "playplay.wasm missing at {}",
            wasm_path.display()
        );
        for engine in ALL_ENGINES {
            let report = run_engine_benchmark(engine, &wasm_path, 256 * 1024, 65536)
                .unwrap_or_else(|e| panic!("{engine} failed: {e}"));
            assert!(
                report.throughput_mb_s > 0.0,
                "{engine} reported non-positive throughput"
            );
        }
    }
}

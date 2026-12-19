// Visual-only iOS subset of Oxyg1/shooting-star-horizon 1b370ca, MIT.
// Use the game's existing line buffer rather than desktop Java/GLSL post-processing.
use std::cell::Cell;
use std::time::Instant;
use horizon_client::world_geometry::WorldGeometry;
use mod_api::{WorldDepth, WorldLine};
use skills::Skill;

thread_local! {
    static NEXT: Cell<Option<Skill>> = const { Cell::new(None) };
    static ACTIVE: Cell<Option<(Skill, Instant, [f64; 3])>> = const { Cell::new(None) };
}

pub(super) fn buttons(out: &mut Vec<String>) {
    out.extend(Skill::ALL.map(|s| s.title().to_owned()));
}

pub(super) fn queue(index: usize) {
    NEXT.set(Skill::ALL.get(index).copied());
}

pub(super) fn draw(game: &super::Game<'_>, draw: &mut WorldGeometry) {
    if !game.native_on("shooting_star") {
        NEXT.set(None);
        ACTIVE.set(None);
        return;
    }
    if game.native_playing() && NEXT.get().is_some()
        && let Some(cam) = game.native_camera()
        && let Some(skill) = NEXT.take()
    {
        let (s, c) = f64::from(cam.yaw).to_radians().sin_cos();
        let [x,y,z] = draw.camera();
        ACTIVE.set(Some((skill, Instant::now(), [x - s * 16., y + 3., z + c * 16.])));
    }
    let Some((skill, start, [x,y,z])) = ACTIVE.get() else { return };
    let t = start.elapsed().as_secs_f64() / 4.0;
    if t >= 1.0 {
        ACTIVE.set(None);
        return;
    }
    let color = skill.color() | (((1.0 - t) * 255.) as u32) << 24;
    let mut line = |a, b| {
        let _ = draw.lines(&[WorldLine::new(a, b, color, 2., WorldDepth::Tested)]);
    };
    if skill == Skill::SevenStars {
        let stars = skills::dipper_flat();
        let star = |i: usize| {
            let [a,b] = stars[i];
            [x + a * 10., y + b * 10., z]
        };
        for [a,b] in skills::DIPPER_LINKS { line(star(a), star(b)); }
        return;
    }
    let radius = match skill {
        Skill::EventHorizon => 7. * (1. - t),
        Skill::Supernova => 12. * t.sqrt(),
        Skill::Gungnir => 10. * t,
        _ => 3. + (t * 10.).sin(),
    };
    let segments = if skill == Skill::Tesseract { 4 } else { 48 };
    let point = |i| {
        let angle = std::f64::consts::TAU * (i as f64 / segments as f64 + t);
        let (s,c) = angle.sin_cos();
        let rise = if skill == Skill::Gravitia { s * radius } else { 0. };
        [x + c * radius, y + rise, z + s * radius]
    };
    for i in 0..segments { line(point(i), point(i+1)); }
    if matches!(skill, Skill::ShootingStar | Skill::Gungnir) {
        line([x, y + 64., z], [x, y - 6., z]);
    }
}

mod skills {
    /// The skills, in the remote's order.
    #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
    pub enum Skill {
        ShootingStar,
        Gungnir,
        SevenStars,
        Tesseract,
        Gravitia,
        /// The port's own: not one of the original's (see `original`).
        EventHorizon,
        /// The port's own too.
        Supernova,
    }

    /// How many skills the remote has.
    pub const SKILLS: usize = 7;
    impl Skill {
        pub const ALL: [Skill; SKILLS] = [
            Skill::ShootingStar,
            Skill::Gungnir,
            Skill::SevenStars,
            Skill::Tesseract,
            Skill::Gravitia,
            Skill::EventHorizon,
            Skill::Supernova,
        ];
        /// The name the remote shows: `SS-01 · Railgun`, as the original's.
        pub fn title(self) -> &'static str {
            match self {
                Skill::ShootingStar => "SS-01 · Railgun",
                Skill::Gungnir => "SS-03 · Gungnir",
                Skill::SevenStars => "SS-04 · Seven Stars",
                Skill::Tesseract => "SS-05 · Tesseract",
                Skill::Gravitia => "SS-06 · Gravitia",
                Skill::EventHorizon => "SS-H1 · Event Horizon",
                Skill::Supernova => "SS-H2 · Supernova",
            }
        }

        /// The skill's colour, `0xRRGGBB`.
        pub fn color(self) -> u32 {
            match self {
                Skill::ShootingStar => 0xFF3248,
                Skill::Gungnir => 0xFF5A1F,
                Skill::SevenStars => 0xB8A8FF,
                Skill::Tesseract => 0x7FF0FF,
                Skill::Gravitia => 0xB078FF,
                Skill::EventHorizon => 0xFFA040,
                Skill::Supernova => 0x9FD8FF,
            }
        }

    }
    pub const DIPPER_LINKS: [[usize; 2]; 7] = [[0, 1], [1, 2], [2, 3], [3, 0], [3, 4], [4, 5], [5, 6]];
    const DIPPER_RA: [f64; 7] = [11.0621, 11.0307, 11.8972, 12.2571, 12.9005, 13.3988, 13.7923];
    const DIPPER_DEC: [f64; 7] = [61.7508, 56.3825, 53.6947, 57.0325, 55.9598, 54.9254, 49.3133];

    pub fn dipper_flat() -> [[f64; 2]; 7] {
        let ra0 = DIPPER_RA.iter().sum::<f64>() / 7.0;
        let dec0 = DIPPER_DEC.iter().sum::<f64>() / 7.0;
        let a0 = (ra0 * 15.0).to_radians();
        let d0 = dec0.to_radians();
        let mut p = [[0.0; 2]; 7];
        for i in 0..7 {
            let a = (DIPPER_RA[i] * 15.0).to_radians();
            let d = DIPPER_DEC[i].to_radians();
            let cosc = d0.sin() * d.sin() + d0.cos() * d.cos() * (a - a0).cos();
            let xi = d.cos() * (a - a0).sin() / cosc;
            let eta = (d0.cos() * d.sin() - d0.sin() * d.cos() * (a - a0).cos()) / cosc;
            p[i] = [-xi, -eta];
        }
        let ax = p[6][0] - p[0][0];
        let az = p[6][1] - p[0][1];
        let turn = -az.atan2(ax);
        let (s, c) = turn.sin_cos();
        let mut min_x = 1.0e9_f64;
        let mut max_x = -1.0e9_f64;
        for q in p.iter_mut() {
            let x = q[0] * c - q[1] * s;
            let z = q[0] * s + q[1] * c;
            *q = [x, z];
            min_x = min_x.min(x);
            max_x = max_x.max(x);
        }
        let w = max_x - min_x;
        let [ox, oz] = p[3];
        for q in p.iter_mut() {
            *q = [(q[0] - ox) / w, (q[1] - oz) / w];
        }
        p
    }

}

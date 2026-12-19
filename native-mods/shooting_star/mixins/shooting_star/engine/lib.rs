// Timeline and geometry from Oxyg1/shooting-star-horizon at 1b370ca (MIT).
pub mod skills;
pub mod cutscenes;
mod nova;
mod horizon;
use cutscenes::{Cutscene, Pose, Shot};
use skills::{Skill, Start};

pub fn film(skill: Skill, target: [f64; 3]) -> Cutscene {
    let power = skill.power().initial;
    let start = Start { skill, mine: true, origin: target, target, yaw: 0., seed: 0, power, speed: 1. };
    match skill {
        Skill::ShootingStar => cutscenes::star(f64::from(power)),
        Skill::Gungnir => cutscenes::gungnir(power),
        Skill::SevenStars => cutscenes::seven(power, std::array::from_fn(|i| {
            let [x,z] = skills::dipper_node(i, 0., 0.04);
            [target[0]+x, target[1], target[2]+z]
        })),
        Skill::Supernova => nova::cutscene(&start),
        Skill::EventHorizon => horizon::cutscene(&start),
        Skill::Gravitia | Skill::Tesseract => {
            let radius = if skill == Skill::Gravitia { 18. } else { 10. };
            Cutscene::from_shots(vec![Shot::cut(0, skill.impact(), move |subject, _, t| {
                let (sin, cos) = (std::f64::consts::TAU * f64::from(t)).sin_cos();
                Pose { position: subject.frame(subject.target, radius*sin, 4. + 10.*f64::from(t), radius*cos),
                    look: subject.target, fov: 65., roll: 0. }
            })])
        }
    }
}

pub fn target([x,y,z]: [f64;3], yaw: f32, pitch: f32) -> [f64;3] {
    let (sin, cos) = f64::from(yaw).to_radians().sin_cos();
    let (up, flat) = f64::from(pitch.clamp(-60.,60.)).to_radians().sin_cos();
    [x - sin*flat*16., y + 1.5 - up*16., z + cos*flat*16.]
}

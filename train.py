"""Train and save a PPO policy for the one-gap course."""

import argparse
from pathlib import Path

from stable_baselines3 import PPO
from stable_baselines3.common.monitor import Monitor

from obby_env import ObbyEnv


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steps", type=int, default=20_000)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--output", type=Path, default=Path("obby_ppo.zip"))
    args = parser.parse_args()
    if args.steps < 1:
        parser.error("--steps must be positive")
    if args.output.suffix != ".zip":
        parser.error("--output must end in .zip")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    env = Monitor(ObbyEnv(), filename=str(args.output.with_suffix(".monitor.csv")))
    try:
        model = PPO(
            "MlpPolicy",
            env,
            n_steps=512,
            batch_size=64,
            seed=args.seed,
            device="cpu",
            verbose=1,
        )
        model.learn(total_timesteps=args.steps)
        model.save(args.output)
    finally:
        env.close()
    print(f"Saved policy to {args.output}")


if __name__ == "__main__":
    main()

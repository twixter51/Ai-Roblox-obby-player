"""Train and save a PPO policy for courses with several gaps."""

import argparse
from pathlib import Path

import numpy as np
import torch
from stable_baselines3 import PPO
from stable_baselines3.common.monitor import Monitor

from obby_env import ObbyEnv


def warm_start(model, gap_count, seed):
    """Learn initial takeoff timing from successful simulated demonstrations."""
    course = ObbyEnv(randomize=True, gap_count=gap_count)
    states, actions = [], []
    for episode in range(256):
        state, _ = course.reset(seed=seed + episode)
        while True:
            distance, _, _, _, grounded, width = state
            action = course.JUMP if grounded and width > 0 and 0 <= distance <= 1.05 else course.WALK
            states.append(state)
            actions.append(action)
            state, _, ended, timed_out, info = course.step(action)
            if ended or timed_out:
                if not info["is_success"]:
                    raise RuntimeError("A training demonstration failed to clear the course.")
                break

    inputs = torch.from_numpy(np.stack(states))
    targets = torch.tensor(actions, dtype=torch.long)
    optimizer = torch.optim.Adam(model.policy.parameters(), lr=0.003)
    for _ in range(25):
        for batch in torch.randperm(len(targets)).split(256):
            logits = model.policy.get_distribution(inputs[batch]).distribution.logits
            loss = torch.nn.functional.cross_entropy(logits, targets[batch])
            optimizer.zero_grad()
            loss.backward()
            optimizer.step()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--steps", type=int, default=30_000)
    parser.add_argument("--gaps", type=int, default=4)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--output", type=Path, default=Path("obby_ppo.zip"))
    args = parser.parse_args()
    if args.steps < 1:
        parser.error("--steps must be positive")
    if args.gaps < 1:
        parser.error("--gaps must be positive")
    if args.output.suffix != ".zip":
        parser.error("--output must end in .zip")

    args.output.parent.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(1)
    stage_counts = sorted({1, min(2, args.gaps), args.gaps})
    course = ObbyEnv(randomize=True)
    env = Monitor(course, filename=str(args.output.with_suffix(".monitor.csv")))
    try:
        model = PPO(
            "MlpPolicy", env, n_steps=512, batch_size=64,
            gamma=0.98, learning_rate=0.00005, seed=args.seed, device="cpu", verbose=1,
        )
        warm_start(model, args.gaps, args.seed)
        for index, count in enumerate(stage_counts):
            course.set_gap_count(count)
            if index:
                model.set_env(env)
            stage_steps = max(1, args.steps // len(stage_counts))
            print(f"Training on {count} gap(s) for {stage_steps} steps.")
            model.learn(total_timesteps=stage_steps, reset_num_timesteps=index == 0)
        model.save(args.output)
    finally:
        env.close()
    print(f"Saved policy to {args.output}")


if __name__ == "__main__":
    main()

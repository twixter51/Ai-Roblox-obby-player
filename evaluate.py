"""Compare PPO, random actions, and a jump rule on the one-gap course."""

import argparse
from pathlib import Path

from stable_baselines3 import PPO

from obby_env import ObbyEnv


def run_episode(env, choose_action, seed):
    state, _ = env.reset(seed=seed)
    env.action_space.seed(seed)
    total_reward = 0.0
    while True:
        state, reward, terminated, truncated, info = env.step(choose_action(state))
        total_reward += reward
        if terminated or truncated:
            return info["is_success"], total_reward


def show_demo(env, choose_action):
    state, _ = env.reset()
    action_names = ("stop", "walk", "jump")
    course = "".join(
        " " if any(edge < x < landing for edge, landing in env.gaps) else "="
        for x in range(int(env.finish))
    ) + "|"
    total_reward = 0.0
    print(f"Course [{course}]   = platform, space = gap, | = finish, @ = agent")
    for step in range(1, env.MAX_STEPS + 1):
        action = choose_action(state)
        state, reward, terminated, truncated, info = env.step(action)
        total_reward += reward
        x, height = env.x, env.y
        column = min(int(x), len(course) - 1)
        position = course[:column] + "@" + course[column + 1:]
        print(f"{step:>2} [{position}]  {action_names[action]:<4}  x={x:>4.1f}  height={height:>4.1f}")
        if terminated or truncated:
            outcome = "finished" if info["is_success"] else "timed out" if truncated else "fell"
            print(f"PPO {outcome} in {step} steps. Total reward: {total_reward:.2f}")
            return


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--episodes", type=int, default=100)
    parser.add_argument("--model", type=Path, default=Path(__file__).with_name("obby_ppo.zip"))
    parser.add_argument("--demo", action="store_true", help="Show each action in one PPO run.")
    parser.add_argument("--gap", type=float, help="Evaluate a fixed gap from 1 to 5 studs.")
    parser.add_argument("--gaps", type=int, default=4, help="Number of gaps per course.")
    args = parser.parse_args()
    if args.episodes < 1:
        parser.error("--episodes must be positive")
    if args.gaps < 1:
        parser.error("--gaps must be positive")
    if not args.model.is_file():
        parser.error("Model missing. Run python train.py first.")

    if args.gap is not None and not 1 <= args.gap <= 5:
        parser.error("--gap must be between 1 and 5 studs")
    env = ObbyEnv(
        randomize=not args.demo and args.gap is None,
        gap_width=ObbyEnv.DEFAULT_GAP if args.gap is None else args.gap,
        gap_count=args.gaps,
    )
    model = PPO.load(args.model, device="cpu")

    def ppo(state):
        action, _ = model.predict(state, deterministic=True)
        return action.item()

    if args.demo:
        show_demo(env, ppo)
        env.close()
        return

    def rule(state):
        distance, _, _, _, grounded, width = state
        return env.JUMP if width > 0 and grounded and 0 <= distance <= 3 else env.WALK

    def random_action(_state):
        return env.action_space.sample()

    print(f"{'Policy':<12} {'Completion':>11} {'Mean reward':>13} {'First finish':>14}")
    for name, policy in (("PPO", ppo), ("Random", random_action), ("Jump rule", rule)):
        results = [run_episode(env, policy, seed) for seed in range(10_000, 10_000 + args.episodes)]
        finishes = [attempt for attempt, (won, _) in enumerate(results, start=1) if won]
        mean_reward = sum(reward for _, reward in results) / args.episodes
        first_finish = str(finishes[0]) if finishes else "none"
        print(f"{name:<12} {len(finishes) / args.episodes:>11.0%} {mean_reward:>13.2f} {first_finish:>14}")
    env.close()


if __name__ == "__main__":
    main()

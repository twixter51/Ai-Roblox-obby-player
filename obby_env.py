"""A straight side-view course with one or more configurable gaps."""

import math

import gymnasium as gym
import numpy as np
from gymnasium import spaces


class ObbyEnv(gym.Env):
    STOP, WALK, JUMP = range(3)
    STEP_SECONDS = 0.1
    WALK_SPEED = 12.0
    JUMP_SPEED = 50.0
    GRAVITY = 196.2
    DEFAULT_GAP = 5.0
    GAP_RANGE = (1.0, 5.0)
    RUNWAY_RANGE = (7.5, 8.2)

    def __init__(self, *, randomize=False, gap_width=DEFAULT_GAP, gap_count=1):
        super().__init__()
        self.randomize = randomize
        self.gap_width = float(gap_width)
        self.set_gap_count(gap_count)
        if not self.GAP_RANGE[0] <= self.gap_width <= self.GAP_RANGE[1]:
            raise ValueError("gap_width must be between 1 and 5 studs")
        self.action_space = spaces.Discrete(3)
        self.observation_space = spaces.Box(
            low=np.array([-20, -25, -12, -200, 0, 0], dtype=np.float32),
            high=np.array([10, 10, 12, 50, 1, 5], dtype=np.float32),
            # distance to edge, height, horzontal velo, vertical velo, grounded, gap width(platform)
        )

    def set_gap_count(self, count):
        if count < 1:
            raise ValueError("gap_count must be positive")
        self.gap_count = count
        self.MAX_STEPS = 30 * count

    def _observation(self):
        edge, landing = (
            self.gaps[self.landed_gaps] if self.landed_gaps < len(self.gaps)
            else (self.finish, self.finish)
        )
        return np.array(
            [edge - self.x, self.y, self.vx, self.vy, self.grounded, landing - edge],
            dtype=np.float32,
        )

    def reset(self, *, seed=None, options=None):
        super().reset(seed=seed)
        edge = self.np_random.uniform(*self.RUNWAY_RANGE) if self.randomize else 8.0
        self.gaps = []
        stride = self.WALK_SPEED * self.STEP_SECONDS
        for _ in range(self.gap_count):
            width = self.np_random.uniform(*self.GAP_RANGE) if self.randomize else self.gap_width
            landing = edge + width
            self.gaps.append((edge, landing))
            # Keep each takeoff edge reachable with the simulator's discrete stride.
            edge += stride * math.ceil((width + 7.5) / stride)
        self.finish = self.gaps[-1][1] + 4
        self.landed_gaps = 0
        self.x = 0.0
        self.y = 0.0
        self.vx = 0.0
        self.vy = 0.0
        self.grounded = True
        self.steps = 0
        return self._observation(), {}

    def step(self, action):
        self.steps += 1
        self.vx = 0.0 if action == self.STOP else self.WALK_SPEED
        jump_penalty = 0.0
        if action == self.JUMP and self.grounded:
            # Discourage jumping repeatedly on the runway between actual gaps.
            if self.landed_gaps == self.gap_count:
                jump_penalty = 1.0
            else:
                _, landing = self.gaps[self.landed_gaps]
                jump_reach = 2 * self.WALK_SPEED * self.JUMP_SPEED / self.GRAVITY
                if landing - self.x > jump_reach - 0.15:
                    jump_penalty = 1.0
            self.vy = self.JUMP_SPEED
            self.grounded = False

        self._advance_physics()

        finished = self.grounded and self.x >= self.finish
        fell = self.y < -5.0
        terminated = finished or fell
        truncated = self.steps >= self.MAX_STEPS and not terminated
        previous_landed = self.landed_gaps
        if self.grounded:
            self.landed_gaps = sum(self.x >= landing for _, landing in self.gaps)
        progress_reward = 4 * (self.landed_gaps - previous_landed) if self.gap_count > 1 else 0

        if finished:
            reward = 10.0
        elif fell or truncated:
            reward = -10.0
        else:
            reward = -0.01 + progress_reward - jump_penalty
        return self._observation(), reward, terminated, truncated, {"is_success": finished}

    def _advance_physics(self):
        # Substeps let us detect the platform crossing between decisions.
        dt = self.STEP_SECONDS / 10
        for _ in range(10):
            self.x += self.vx * dt
            on_platform = not any(edge < self.x < landing for edge, landing in self.gaps)
            if self.grounded and on_platform:
                continue
            self.grounded = False
            previous_y = self.y
            self.y += self.vy * dt - 0.5 * self.GRAVITY * dt**2
            self.vy -= self.GRAVITY * dt
            if previous_y >= 0 >= self.y and on_platform:
                self.y = self.vy = 0.0
                self.grounded = True

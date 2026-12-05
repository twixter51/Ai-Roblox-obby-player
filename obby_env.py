"""A side-view course with one three-stud gap."""

import gymnasium as gym
import numpy as np
from gymnasium import spaces


class ObbyEnv(gym.Env):
    STOP, WALK, JUMP = range(3)
    STEP_SECONDS = 0.1
    WALK_SPEED = 12.0
    JUMP_SPEED = 50.0
    GRAVITY = 196.2
    EDGE = 8.0
    LANDING = 11.0
    FINISH = 15.0
    MAX_STEPS = 60

    def __init__(self):
        super().__init__()
        self.action_space = spaces.Discrete(3)
        self.observation_space = spaces.Box(
            low=np.array([-20, -25, -12, -200, 0], dtype=np.float32),
            high=np.array([8, 10, 12, 50, 1], dtype=np.float32),
        )

    def _observation(self):
        return np.array(
            [self.EDGE - self.x, self.y, self.vx, self.vy, self.grounded],
            dtype=np.float32,
        )

    def reset(self, *, seed=None, options=None):
        super().reset(seed=seed)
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
        if action == self.JUMP and self.grounded:
            self.vy = self.JUMP_SPEED
            self.grounded = False

        # Substeps let us detect the platform crossing between decisions.
        dt = self.STEP_SECONDS / 10
        for _ in range(10):
            self.x += self.vx * dt
            on_platform = self.x <= self.EDGE or self.x >= self.LANDING
            if self.grounded and on_platform:
                continue
            self.grounded = False
            previous_y = self.y
            self.y += self.vy * dt - 0.5 * self.GRAVITY * dt**2
            self.vy -= self.GRAVITY * dt
            if previous_y >= 0 >= self.y and on_platform:
                self.y = self.vy = 0.0
                self.grounded = True

        finished = self.grounded and self.x >= self.FINISH
        fell = self.y < -5.0
        terminated = finished or fell
        truncated = self.steps >= self.MAX_STEPS and not terminated
        reward = 10.0 if finished else -10.0 if fell else -0.01
        return self._observation(), reward, terminated, truncated, {"is_success": finished}

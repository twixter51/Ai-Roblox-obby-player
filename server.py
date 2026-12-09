from functools import lru_cache
from pathlib import Path
from typing import Literal

import numpy as np
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field
from stable_baselines3 import PPO

app = FastAPI()
MODEL_PATH = Path(__file__).with_name("obby_ppo.zip")
Action = Literal["stop", "walk", "jump"]
ACTIONS: tuple[Action, ...] = ("stop", "walk", "jump")


class Observation(BaseModel):
    distance_to_edge: float = Field(allow_inf_nan=False)
    grounded: bool


class PolicyObservation(Observation):
    height: float = Field(allow_inf_nan=False)
    horizontal_speed: float = Field(allow_inf_nan=False)
    vertical_speed: float = Field(allow_inf_nan=False)
    gap_width: float = Field(ge=0, allow_inf_nan=False)


class Rewarding(BaseModel):
    died: bool


@app.post("/action")
def action(observation: Observation) -> dict[str, Literal["walk", "jump"]]:
    if observation.grounded and 0 <= observation.distance_to_edge <= 3:
        return {"action": "jump"}
    return {"action": "walk"}


@lru_cache(maxsize=1)
def load_policy() -> PPO:
    if not MODEL_PATH.is_file():
        raise HTTPException(status_code=503, detail="Run python train.py to create obby_ppo.zip.")
    return PPO.load(MODEL_PATH, device="cpu")


@app.post("/policy")
def policy(observation: PolicyObservation) -> dict[str, Action]:
    state = np.array(
        [
            observation.distance_to_edge,
            observation.height,
            observation.horizontal_speed,
            observation.vertical_speed,
            observation.grounded,
            observation.gap_width,
        ],
        dtype=np.float32,
    )
    action_id, _ = load_policy().predict(state, deterministic=True)
    return {"action": ACTIONS[action_id.item()]}


@app.post("/reward")
def reward(rewarding: Rewarding) -> bool:
    if rewarding.died:
        return False
    else:
        return True

from datetime import datetime
from typing import List, Optional
from pydantic import BaseModel, Field


class ReviewCreate(BaseModel):
    tour_id: Optional[str] = Field(default=None, alias="tourId")
    author_name: Optional[str] = Field(default=None, alias="authorName")
    rating: float
    comment: str
    photos: List[str] = Field(default_factory=list)

    model_config = {
        "populate_by_name": True,
    }


class ReviewResponse(BaseModel):
    id: str
    tour_id: str = Field(alias="tourId")
    author_name: str = Field(alias="authorName")
    rating: float
    comment: str
    photos: List[str] = Field(default_factory=list)
    created_at: datetime = Field(alias="createdAt")

    model_config = {
        "populate_by_name": True,
        "from_attributes": True,
    }

from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.auth.models import User
from app.database import get_db
from app.dependencies import get_current_user
from app.reviews.models import Review
from app.reviews.schemas import ReviewCreate, ReviewResponse
from app.tours.models import Tour

router = APIRouter(prefix="/reviews", tags=["Отзывы"])


def _review_to_response(r: Review) -> ReviewResponse:
    return ReviewResponse(
        id=r.id,
        tourId=r.tour_id,
        authorName=r.author_name,
        rating=r.rating,
        comment=r.comment,
        photos=r.photos or [],
        createdAt=r.created_at,
    )


def _list_reviews(tour_id: str, db: Session) -> List[ReviewResponse]:
    reviews = db.query(Review).filter(Review.tour_id == tour_id).order_by(Review.created_at.desc()).all()
    return [_review_to_response(r) for r in reviews]


def _save_review(tour_id: str, review_in: ReviewCreate, current_user: User, db: Session) -> ReviewResponse:
    tour = db.query(Tour).filter(Tour.id == tour_id).first()
    if not tour:
        raise HTTPException(status_code=404, detail="Тур не найден")
    if current_user.agency and current_user.agency.id == tour.agency_id:
        raise HTTPException(status_code=403, detail="Турфирма не может оставлять отзывы на свои туры")
    if not 1 <= review_in.rating <= 5:
        raise HTTPException(status_code=400, detail="Оценка должна быть от 1 до 5")
    comment = (review_in.comment or "").strip()
    if not comment:
        raise HTTPException(status_code=400, detail="Напишите пару слов о туре")

    # Один отзыв от человека на тур: повторный отзыв обновляет прежний
    review = (
        db.query(Review)
        .filter(Review.tour_id == tour.id, Review.user_id == current_user.id)
        .first()
    )
    if review is None:
        review = Review(tour_id=tour.id, user_id=current_user.id)
        db.add(review)
    review.author_name = (review_in.author_name or "").strip()[:255] or current_user.full_name or "Путешественник"
    review.rating = round(float(review_in.rating), 1)
    review.comment = comment[:5000]
    db.flush()

    ratings = [r.rating for r in db.query(Review).filter(Review.tour_id == tour.id).all()]
    tour.rating = round(sum(ratings) / len(ratings), 1)
    tour.reviews_count = len(ratings)

    db.commit()
    db.refresh(review)
    from app.tours.router import invalidate_tours_cache
    invalidate_tours_cache()
    return _review_to_response(review)


@router.get("/tours/{tour_id}", response_model=List[ReviewResponse])
def get_tour_reviews(tour_id: str, db: Session = Depends(get_db)):
    return _list_reviews(tour_id, db)


# Путь, по которому отзывы запрашивает приложение
@router.get("/tour/{tour_id}", response_model=List[ReviewResponse], include_in_schema=False)
def get_tour_reviews_app(tour_id: str, db: Session = Depends(get_db)):
    return _list_reviews(tour_id, db)


@router.post("/tours/{tour_id}", response_model=ReviewResponse, status_code=status.HTTP_201_CREATED)
def add_review(
    tour_id: str,
    review_in: ReviewCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    """Отзыв о туре. Только для вошедших пользователей, оценка 1–5."""
    return _save_review(tour_id, review_in, current_user, db)


# Приложение отправляет отзыв на /reviews с tourId в теле
@router.post("", response_model=ReviewResponse, status_code=status.HTTP_201_CREATED)
def add_review_app(
    review_in: ReviewCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    return _save_review(review_in.tour_id, review_in, current_user, db)
